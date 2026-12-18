import Foundation

/// Iguala el volum (opcional), barreja una mica els canals (opcional), apuja el volum i limita els pics abans que saturin. El limitador mira uns
/// 4 ms endavant: abaixa el guany progressivament en lloc de retallar l'ona.
final class Booster {
    static let ceiling = 0.97
    private static let window = 64

    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private var pendingGain = 1.0, pendingRate = 48000.0
    private var wanted = 1.0, rate = 48000.0
    private var pendingLevel = false, pendingCrossfeed = false
    private var leveling = false, crossfeed = false

    // Igualador: puja el que és fluix i abaixa el que és fort, a poc a poc.
    private var power = 0.0, levelGain = 1.0
    // Barreja de canals: el so de cada costat arriba una mica, filtrat i tard, a l'altre.
    private var feed = SIMD2<Double>.zero
    private let feedDelay = UnsafeMutablePointer<SIMD2<Double>>.allocate(capacity: 32)
    private var feedIndex = 0

    // Estat del fil d'àudio; memòria reservada per endavant.
    private let delay = UnsafeMutablePointer<SIMD2<Double>>.allocate(capacity: window)
    private let held = UnsafeMutablePointer<Double>.allocate(capacity: window)
    private let minValue = UnsafeMutablePointer<Double>.allocate(capacity: window)
    private let minTime = UnsafeMutablePointer<Int>.allocate(capacity: window)
    private var head = 0, count = 0, time = 0
    private var gain = 1.0, hold = 1.0

    init() {
        lock.initialize(to: os_unfair_lock())
        delay.initialize(repeating: .zero, count: Self.window)
        held.initialize(repeating: 1, count: Self.window)
        minValue.initialize(repeating: 1, count: Self.window)
        minTime.initialize(repeating: 0, count: Self.window)
        feedDelay.initialize(repeating: .zero, count: 32)
    }

    func update(decibels: Double, sampleRate: Double) {
        os_unfair_lock_lock(lock)
        (pendingGain, pendingRate) = (pow(10, decibels / 20), sampleRate)
        os_unfair_lock_unlock(lock)
    }

    func setEnhancements(leveling: Bool, crossfeed: Bool) {
        os_unfair_lock_lock(lock)
        (pendingLevel, pendingCrossfeed) = (leveling, crossfeed)
        os_unfair_lock_unlock(lock)
    }

    func beginBlock() {
        guard os_unfair_lock_trylock(lock) else { return }
        (wanted, rate, leveling, crossfeed) = (pendingGain, pendingRate, pendingLevel, pendingCrossfeed)
        os_unfair_lock_unlock(lock)
    }

    func process(_ l: Float, _ r: Float) -> (Float, Float) {
        let n = Self.window
        gain += (wanted - gain) * min(1, 8 / rate)   // sense salts en moure el control
        var input = SIMD2(Double(l), Double(r))

        if leveling {
            // Objectiu -20 dBFS RMS; com a molt +10 dB i -8 dB. No toca els silencis.
            power += ((input * input).sum() / 2 - power) * min(1, 2.5 / rate)
            if power > 1e-7 {
                let target = min(max(0.1 / power.squareRoot(), 0.4), 3.16)
                levelGain += (target - levelGain) * min(1, (target < levelGain ? 3 : 0.4) / rate)
            }
            input *= levelGain
        }

        if crossfeed {
            // Paso baix a 700 Hz i 0,3 ms de retard, a -6 dB: com escoltar uns altaveus.
            let i = feedIndex % 32, late = feedDelay[(feedIndex + 32 - min(Int(0.0003 * rate), 31)) % 32]
            feedDelay[i] = input
            feedIndex += 1
            feed += (late - feed) * min(1, 2 * Double.pi * 700 / rate)
            input = (input + SIMD2(feed[1], feed[0]) * 0.5) / 1.25
        }

        let x = input * gain
        let peak = max(abs(x[0]), abs(x[1]))
        let needed = peak > Self.ceiling ? Self.ceiling / peak : 1

        // Mínim dels últims n guanys (cua monòtona).
        if count > 0 && minTime[head] <= time - n { head = (head + 1) % n; count -= 1 }
        while count > 0 && minValue[(head + count - 1) % n] >= needed { count -= 1 }
        let tail = (head + count) % n
        (minValue[tail], minTime[tail]) = (needed, time)
        count += 1
        let lowest = minValue[head]

        // Baixa de seguida, es recupera a poc a poc; la mitjana en suavitza el canvi.
        hold = min(lowest, hold + (lowest - hold) * min(1, 8 / rate))
        let i = time % n
        held[i] = hold
        delay[i] = x
        var sum = 0.0
        for k in 0..<n { sum += held[k] }
        time += 1
        let y = delay[time % n] * (sum / Double(n))
        return (Float(y[0]), Float(y[1]))
    }
}
