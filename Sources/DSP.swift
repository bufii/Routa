import Foundation

/// Un filtre de l'equalitzador paramètric.
struct Band {
    enum Kind { case peak, lowShelf, highShelf }
    let kind: Kind
    let freq: Double
    let gain: Double
    let q: Double
}

/// Coeficients d'un biquad (fórmules del "Audio EQ Cookbook" de R. Bristow-Johnson).
struct Biquad {
    var b0, b1, b2, a1, a2: Double

    init(_ band: Band, sampleRate: Double) {
        let a = pow(10, band.gain / 40)
        let w = 2 * Double.pi * min(band.freq, sampleRate * 0.45) / sampleRate
        let cosw = cos(w)
        let alpha = sin(w) / (2 * band.q)
        let s = 2 * a.squareRoot() * alpha
        let n0, n1, n2, d0, d1, d2: Double
        switch band.kind {
        case .peak:
            (n0, n1, n2) = (1 + alpha * a, -2 * cosw, 1 - alpha * a)
            (d0, d1, d2) = (1 + alpha / a, -2 * cosw, 1 - alpha / a)
        case .lowShelf:
            n0 = a * ((a + 1) - (a - 1) * cosw + s)
            n1 = 2 * a * ((a - 1) - (a + 1) * cosw)
            n2 = a * ((a + 1) - (a - 1) * cosw - s)
            d0 = (a + 1) + (a - 1) * cosw + s
            d1 = -2 * ((a - 1) + (a + 1) * cosw)
            d2 = (a + 1) + (a - 1) * cosw - s
        case .highShelf:
            n0 = a * ((a + 1) + (a - 1) * cosw + s)
            n1 = -2 * a * ((a - 1) + (a + 1) * cosw)
            n2 = a * ((a + 1) + (a - 1) * cosw - s)
            d0 = (a + 1) - (a - 1) * cosw + s
            d1 = 2 * ((a - 1) - (a + 1) * cosw)
            d2 = (a + 1) - (a - 1) * cosw - s
        }
        (b0, b1, b2, a1, a2) = (n0 / d0, n1 / d0, n2 / d0, d1 / d0, d2 / d0)
    }

    /// Guany en dB a una freqüència concreta.
    func response(at freq: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * freq / sampleRate
        func power(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let re = c0 + c1 * cos(w) + c2 * cos(2 * w)
            let im = c1 * sin(w) + c2 * sin(2 * w)
            return re * re + im * im
        }
        return 10 * log10(power(b0, b1, b2) / power(1, a1, a2))
    }
}

/// Cadena de filtres estèreo. `update` es crida des de la interfície i
/// `process` des del fil d'àudio, que no s'ha de bloquejar mai.
final class Equalizer {
    static let maxBands = 32
    private let lock = os_unfair_lock_t.allocate(capacity: 1)
    private let pending = UnsafeMutablePointer<Biquad>.allocate(capacity: maxBands)
    private let active = UnsafeMutablePointer<Biquad>.allocate(capacity: maxBands)
    private let state = UnsafeMutablePointer<Double>.allocate(capacity: maxBands * 2 * 2)
    private var pendingCount = 0, activeCount = 0
    private var pendingGain = 1.0, gain = 1.0
    private var dirty = false

    init() {
        lock.initialize(to: os_unfair_lock())
        state.initialize(repeating: 0, count: Self.maxBands * 4)
    }

    /// Retorna el preamplificador (dB) aplicat per evitar la saturació.
    @discardableResult
    func update(bands: [Band], sampleRate: Double) -> Double {
        let filters = bands.prefix(Self.maxBands).map { Biquad($0, sampleRate: sampleRate) }
        var peak = 0.0
        for i in 0...400 {
            let f = 20 * pow(1000, Double(i) / 400)   // 20 Hz – 20 kHz
            if f < sampleRate / 2 {
                peak = max(peak, filters.reduce(0) { $0 + $1.response(at: f, sampleRate: sampleRate) })
            }
        }
        os_unfair_lock_lock(lock)
        for (i, f) in filters.enumerated() { pending[i] = f }
        pendingCount = filters.count
        pendingGain = pow(10, -peak / 20)
        dirty = true
        os_unfair_lock_unlock(lock)
        return -peak
    }

    func beginBlock() {
        guard os_unfair_lock_trylock(lock) else { return }
        if dirty {
            active.update(from: pending, count: pendingCount)
            activeCount = pendingCount
            gain = pendingGain
            dirty = false
        }
        os_unfair_lock_unlock(lock)
    }

    /// channel: 0 (esquerre) o 1 (dret).
    func process(_ x: Float, channel: Int) -> Float {
        var v = Double(x) * gain
        for i in 0..<activeCount {
            let c = active[i]
            let z = state + (i * 2 + channel) * 2
            let y = c.b0 * v + z[0]
            z[0] = c.b1 * v - c.a1 * y + z[1]
            z[1] = c.b2 * v - c.a2 * y
            v = y
        }
        return Float(v)   // els pics els controla el Booster
    }
}

/// El canal d'una font de so: volum i estil propis abans de la barreja.
final class Strip {
    let equalizer = Equalizer()
    var volume = 1.0              // l'escriu la interfície; el fil d'àudio només el llegeix
    private var gain = 1.0

    /// Suma `frames` mostres estèreo entrellaçades de `input` a `mix`.
    func add(_ input: UnsafePointer<Float>, channels: Int, to mix: UnsafeMutablePointer<Float>, frames: Int) {
        equalizer.beginBlock()
        let target = volume
        for f in 0..<frames {
            gain += (target - gain) * 0.001   // sense salts en moure el control
            mix[2 * f] += equalizer.process(input[f * channels], channel: 0) * Float(gain)
            mix[2 * f + 1] += equalizer.process(input[f * channels + min(1, channels - 1)], channel: 1) * Float(gain)
        }
    }
}
