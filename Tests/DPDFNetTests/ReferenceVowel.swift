import Foundation

/// A voiced harmonic source with three formants and a varying pitch.
enum ReferenceVowel {
    private static let amplitudes: [Double] = (1...24).map { harmonic in
        let frequency = Double(harmonic) * 140
        func formant(_ center: Double, width: Double) -> Double {
            let distance = (frequency - center) / width
            return exp(-distance * distance)
        }
        return 0.15 * (0.4 * formant(650, width: 160) + 0.32 * formant(1300, width: 210)
            + 0.14 * formant(2450, width: 300) + 0.28 / Double(harmonic))
    }

    static func samples(count: Int, rate: Double, offset: Double = 0) -> [Float] {
        (0..<count).map { index in
            let time = offset + Double(index) / rate
            let phase = 2 * Double.pi * 140 * time + 4 * (1 - cos(2 * .pi * 3 * time))
            var sum = 0.0
            for i in amplitudes.indices { sum += amplitudes[i] * sin(Double(i + 1) * phase) }
            return Float(sum * (0.55 + 0.45 * sin(time * 2 * .pi * 3)))
        }
    }
}
