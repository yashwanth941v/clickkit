import Foundation
import CoreFoundation

// Minimal Swift shims for the private MultitouchSupport.framework SPI.
//
// This is the same touch source MiddleClick uses to recognize fingers on the
// Magic Mouse / trackpad surface. Only the finger count is read here; touch
// coordinates are never inspected, stored, or logged.

typealias MTFrameCallback = @convention(c) (
    _ device: UnsafeRawPointer?,
    _ touches: UnsafeRawPointer?,
    _ numberOfTouches: Int32,
    _ timestamp: Double,
    _ frame: Int32
) -> Void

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
