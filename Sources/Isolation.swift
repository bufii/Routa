import Foundation

/// Tons de la prova d'oïda: polsos de mig segon perquè el llindar es noti millor.
final class ToneGenerator {
    var frequency = 1000.0   // l'escriu la interfície; el fil d'àudio només el llegeix
    var level = 0.0          // amplitud; 0 = apagat
    /// Prova de sincronia: un "tic" a cada segon exacte del rellotge del Mac, el mateix a totes les sortides.
    var ticks = false
    private var phase = 0.0, time = 0.0, envelope = 0.0, tickPhase = 0.0

    /// `hostSeconds`: quan sonarà la primera mostra, en el rellotge comú del Mac.
    func add(to mix: UnsafeMutablePointer<Float>, frames: Int, rate: Double, hostSeconds: Double? = nil) {
        if ticks, let start = hostSeconds {
            for f in 0..<frames {
                let since = (start + Double(f) / rate).truncatingRemainder(dividingBy: 1)
                guard since < 0.03 else { continue }
                tickPhase += 2 * .pi * 1500 / rate
                let sample = Float(sin(tickPhase) * 0.3 * exp(-since * 150))
                mix[2 * f] += sample
                mix[2 * f + 1] += sample
            }
        }
        let (frequency, level) = (frequency, level)
        guard level > 0 || envelope > 1e-6 else { return }
        for f in 0..<frames {
            time += 1 / rate
            let on = level > 0 && time.truncatingRemainder(dividingBy: 1) < 0.5
            envelope += ((on ? 1 : 0) - envelope) * min(1, 200 / rate)   // rampes de ~5 ms, sense clics
            phase += 2 * .pi * frequency / rate
            if phase > 2 * .pi { phase -= 2 * .pi }
            let sample = Float(sin(phase) * level * envelope)
            mix[2 * f] += sample
            mix[2 * f + 1] += sample
        }
    }
}

/// Retarda una sortida perquè soni alhora que les altres. Fins a 1 s.
final class DelayLine {
    private static let capacity = 192_000
    private let buffer = UnsafeMutablePointer<SIMD2<Float>>.allocate(capacity: capacity)
    private var index = 0
    var seconds = 0.0   // l'escriu la interfície; el fil d'àudio només el llegeix

    init() { buffer.initialize(repeating: .zero, count: Self.capacity) }

    func process(_ l: Float, _ r: Float, delay: Int) -> (Float, Float) {
        guard delay > 0 else { return (l, r) }
        buffer[index] = SIMD2(l, r)
        let out = buffer[(index + Self.capacity - min(delay, Self.capacity - 1)) % Self.capacity]
        index = (index + 1) % Self.capacity
        return (out[0], out[1])
    }
}

/// Complement de la cancel·lació de soroll: so emmascarador quan no hi ha música
/// i reforç dels passatges fluixos quan n'hi ha.
final class Isolation {
    struct Settings: Equatable {
        var masking = false
        var deep = false          // true: greu (marró); false: suau (rosa), millor per a veus
        var maskLevel = 0.4       // 0...1
        var liftQuiet = false
    }

    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private var pending = Settings(), pendingRate = 48000.0
    private var settings = Settings(), rate = 48000.0

    // Estat del fil d'àudio.
    private var seed: UInt64 = 0x9E3779B97F4A7C15
    private var pink = (SIMD4<Double>.zero, SIMD4<Double>.zero)
    private var brown = SIMD2<Double>.zero
    private var sinceMusic = 1e9
    private var maskGain = 0.0, envelope = 0.0, lift = 1.0

    init() { lock.initialize(to: os_unfair_lock()) }

    /// De -54 a -24 dBFS RMS: mai arriba a ser fort.
    static func amplitude(_ level: Double) -> Double { pow(10, (-54 + 30 * min(max(level, 0), 1)) / 20) }

    func update(_ new: Settings, sampleRate: Double) {
        os_unfair_lock_lock(lock)
        (pending, pendingRate) = (new, sampleRate)
        os_unfair_lock_unlock(lock)
    }

    func beginBlock() {
        guard os_unfair_lock_trylock(lock) else { return }
        (settings, rate) = (pending, pendingRate)
        os_unfair_lock_unlock(lock)
    }

    private func white() -> Double {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Double(Int64(bitPattern: seed)) / Double(Int64.max)
    }

    /// Filtre rosa de Paul Kellet (versió econòmica), normalitzat a RMS ≈ 1.
    private func pinkSample(_ s: inout SIMD4<Double>) -> Double {
        let w = white()
        s[0] = 0.99765 * s[0] + w * 0.0990460
        s[1] = 0.96300 * s[1] + w * 0.2965164
        s[2] = 0.57000 * s[2] + w * 1.0526913
        return (s[0] + s[1] + s[2] + w * 0.1848) * Self.pinkNorm
    }
    static let pinkNorm = 0.585
    static let brownNorm = 0.298

    func process(_ l: Float, _ r: Float) -> (Float, Float) {
        var (left, right) = (Double(l), Double(r))
        let level = max(abs(left), abs(right))

        // Reforç: puja fins a 9 dB el que queda per sota de -24 dBFS.
        envelope = level > envelope ? envelope + (level - envelope) * min(1, 200 / rate)
                                    : envelope * (1 - 1.5 / rate)
        var target = 1.0
        if settings.liftQuiet, envelope > 0.001 {
            target = min(max((0.063 / envelope).squareRoot(), 1), 2.8)
        }
        lift += (target - lift) * min(1, (target < lift ? 100 : 1.5) / rate)
        let safe = level * lift > 0.98 ? max(1, 0.98 / level) : lift
        left *= safe
        right *= safe

        // Emmascarador: s'esvaeix quan sona música i torna 2 s després que pari.
        sinceMusic = level > 0.001 ? 0 : sinceMusic + 1
        let wanted = settings.masking && sinceMusic > 2 * rate ? Self.amplitude(settings.maskLevel) : 0
        maskGain += (wanted - maskGain) * (wanted < maskGain ? 4 : 1) / rate
        if maskGain > 1e-6 {
            if settings.deep {
                brown = brown * 0.985 + SIMD2(white(), white())
                left += brown[0] * Self.brownNorm * maskGain
                right += brown[1] * Self.brownNorm * maskGain
            } else {
                left += pinkSample(&pink.0) * maskGain
                right += pinkSample(&pink.1) * maskGain
            }
        }
        return (Float(max(-1, min(1, left))), Float(max(-1, min(1, right))))
    }
}
