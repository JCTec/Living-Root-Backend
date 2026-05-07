import Vapor

extension Request {
    func currentIoTDevice() -> IoTDevice? {
        auth.get(IoTDevice.self)
    }

    func requireCurrentIoTDevice() throws -> IoTDevice {
        guard let device = currentIoTDevice() else {
            throw Abort(.unauthorized, reason: "Device access token authentication required.")
        }
        return device
    }

    func currentDeviceAuthToken() -> DeviceAuthToken? {
        auth.get(DeviceAuthToken.self)
    }

    func requireCurrentDeviceAuthToken() throws -> DeviceAuthToken {
        guard let token = currentDeviceAuthToken() else {
            throw Abort(.unauthorized, reason: "Device refresh token authentication required.")
        }
        return token
    }
}
