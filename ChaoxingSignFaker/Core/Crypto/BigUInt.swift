import Foundation

struct BigUInt: Equatable, Comparable {
    private(set) var limbs: [UInt32]

    static let zero = BigUInt(0)
    static let one = BigUInt(1)

    init(_ value: UInt64) {
        if value == 0 {
            limbs = []
        } else if value <= UInt64(UInt32.max) {
            limbs = [UInt32(value)]
        } else {
            limbs = [UInt32(truncatingIfNeeded: value), UInt32(value >> 32)].normalized
        }
    }

    init(data: Data) {
        let bytes = [UInt8](data)
        var result: [UInt32] = []
        var offset = bytes.count
        while offset > 0 {
            let start = max(0, offset - 4)
            var value: UInt32 = 0
            for index in start..<offset {
                value = (value << 8) | UInt32(bytes[index])
            }
            result.append(value)
            offset = start
        }
        limbs = result.normalized
    }

    var isZero: Bool { limbs.isEmpty }

    var bitCount: Int {
        guard let last = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - last.leadingZeroBitCount)
    }

    func bit(at index: Int) -> Bool {
        guard index >= 0 else { return false }
        let limbIndex = index / 32
        guard limbIndex < limbs.count else { return false }
        return (limbs[limbIndex] >> UInt32(index % 32)) & 1 == 1
    }

    func shiftedLeftOne() -> BigUInt {
        guard !isZero else { return .zero }
        var result = [UInt32](repeating: 0, count: limbs.count + 1)
        var carry: UInt32 = 0
        for index in 0..<limbs.count {
            let value = limbs[index]
            result[index] = (value << 1) | carry
            carry = value >> 31
        }
        result[limbs.count] = carry
        return BigUInt(limbs: result.normalized)
    }

    func settingLowBit() -> BigUInt {
        var result = limbs
        if result.isEmpty {
            result = [1]
        } else {
            result[0] |= 1
        }
        return BigUInt(limbs: result)
    }

    func adding(_ other: BigUInt) -> BigUInt {
        let count = max(limbs.count, other.limbs.count)
        var result = [UInt32](repeating: 0, count: count + 1)
        var carry: UInt64 = 0
        for index in 0..<count {
            let left = index < limbs.count ? UInt64(limbs[index]) : 0
            let right = index < other.limbs.count ? UInt64(other.limbs[index]) : 0
            let sum = left + right + carry
            result[index] = UInt32(truncatingIfNeeded: sum)
            carry = sum >> 32
        }
        result[count] = UInt32(truncatingIfNeeded: carry)
        return BigUInt(limbs: result.normalized)
    }

    func subtracting(_ other: BigUInt) -> BigUInt {
        var result = [UInt32](repeating: 0, count: limbs.count)
        var borrow: Int64 = 0
        for index in 0..<limbs.count {
            let left = Int64(limbs[index])
            let right = index < other.limbs.count ? Int64(other.limbs[index]) : 0
            var difference = left - right - borrow
            if difference < 0 {
                difference += Int64(UInt32.max) + 1
                borrow = 1
            } else {
                borrow = 0
            }
            result[index] = UInt32(difference)
        }
        return BigUInt(limbs: result.normalized)
    }

    func multiplied(by other: BigUInt) -> BigUInt {
        guard !isZero, !other.isZero else { return .zero }
        var result = [UInt32](repeating: 0, count: limbs.count + other.limbs.count)
        for leftIndex in 0..<limbs.count {
            var carry: UInt64 = 0
            for rightIndex in 0..<other.limbs.count {
                let index = leftIndex + rightIndex
                let product = UInt64(limbs[leftIndex]) * UInt64(other.limbs[rightIndex])
                    + UInt64(result[index]) + carry
                result[index] = UInt32(truncatingIfNeeded: product)
                carry = product >> 32
            }
            var index = leftIndex + other.limbs.count
            while carry > 0, index < result.count {
                let sum = UInt64(result[index]) + carry
                result[index] = UInt32(truncatingIfNeeded: sum)
                carry = sum >> 32
                index += 1
            }
        }
        return BigUInt(limbs: result.normalized)
    }

    func modulo(_ modulus: BigUInt) -> BigUInt {
        precondition(!modulus.isZero, "modulus must not be zero")
        guard self >= modulus else { return self }
        var remainder = BigUInt.zero
        for index in stride(from: bitCount - 1, through: 0, by: -1) {
            remainder = remainder.shiftedLeftOne()
            if bit(at: index) {
                remainder = remainder.settingLowBit()
            }
            if remainder >= modulus {
                remainder = remainder.subtracting(modulus)
            }
        }
        return remainder
    }

    func data(byteCount: Int) -> Data? {
        guard byteCount >= 0, bitCount <= byteCount * 8 else { return nil }
        var bytes = [UInt8](repeating: 0, count: byteCount)
        for index in 0..<byteCount {
            let limbIndex = index / 4
            let shift = UInt32((index % 4) * 8)
            let byte = limbIndex < limbs.count ? UInt8((limbs[limbIndex] >> shift) & 0xff) : 0
            bytes[byteCount - 1 - index] = byte
        }
        return Data(bytes)
    }

    static func < (lhs: BigUInt, rhs: BigUInt) -> Bool {
        if lhs.limbs.count != rhs.limbs.count {
            return lhs.limbs.count < rhs.limbs.count
        }
        for index in stride(from: lhs.limbs.count - 1, through: 0, by: -1) {
            if lhs.limbs[index] != rhs.limbs[index] {
                return lhs.limbs[index] < rhs.limbs[index]
            }
        }
        return false
    }

    static func modPow(base: BigUInt, exponent: BigUInt, modulus: BigUInt) -> BigUInt {
        precondition(!modulus.isZero, "modulus must not be zero")
        var result = BigUInt.one
        var factor = base.modulo(modulus)
        let bits = exponent.bitCount
        for index in 0..<bits {
            if exponent.bit(at: index) {
                result = result.multiplied(by: factor).modulo(modulus)
            }
            factor = factor.multiplied(by: factor).modulo(modulus)
        }
        return result
    }

    private init(limbs: [UInt32]) {
        self.limbs = limbs
    }
}

private extension Array where Element == UInt32 {
    var normalized: [UInt32] {
        var result = self
        while result.last == 0 {
            result.removeLast()
        }
        return result
    }
}
