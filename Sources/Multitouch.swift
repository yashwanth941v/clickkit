import Foundation
import CoreFoundation

// Minimal Swift shims for the private MultitouchSupport.framework SPI.
//
// This is the same touch source MiddleClick uses to recognize fingers on the
// Magic Mouse / trackpad surface. Only the finger count and normalized touch
// positions (to ignore fingers resting in the outer edge band) are read here.
// Nothing is stored, logged, or sent anywhere.
//
// Adapted from MiddleClick (https://github.com/artginzburg/MiddleClick),
// GPL-3.0. Modified for ClickKit, 2026. See CREDITS.md and LICENSE.

typealias MTFrameCallback = @convention(c) (
    _ device: UnsafeRawPointer?,
    _ touches: UnsafeRawPointer?,
    _ numberOfTouches: Int32,
    _ timestamp: Double,
    _ frame: Int32
) -> Void

// Layout of the MTTouch struct from MultitouchSupport, verified to match the
// framework's C struct (size 96, normalizedVector at offset 32).
struct MTPoint {
    var x: Float
    var y: Float
}

struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var stage: Int32
    var fingerID: Int32
    var handID: Int32
    var normalizedVector: MTVector
    var total: Float
    var pressure: Float
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absoluteVector: MTVector
    var unknown14: Int32
    var unknown15: Int32
    var density: Float
}

@_silgen_name("MTDeviceCreateList")
func MTDeviceCreateList() -> Unmanaged<CFMutableArray>?

@_silgen_name("MTRegisterContactFrameCallback")
func MTRegisterContactFrameCallback(_ device: UnsafeRawPointer, _ callback: MTFrameCallback) -> Bool

@_silgen_name("MTUnregisterContactFrameCallback")
func MTUnregisterContactFrameCallback(_ device: UnsafeRawPointer, _ callback: MTFrameCallback) -> Bool

@_silgen_name("MTDeviceStart")
func MTDeviceStart(_ device: UnsafeRawPointer, _ runMode: Int32)

@_silgen_name("MTDeviceStop")
func MTDeviceStop(_ device: UnsafeRawPointer)

@_silgen_name("MTDeviceGetDeviceID")
func MTDeviceGetDeviceID(_ device: UnsafeRawPointer, _ deviceID: UnsafeMutablePointer<UInt64>) -> Int32

@_silgen_name("MTDeviceIsBuiltIn")
func MTDeviceIsBuiltIn(_ device: UnsafeRawPointer) -> Bool
