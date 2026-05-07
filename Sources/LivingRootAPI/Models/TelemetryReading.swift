import Fluent
import Foundation

final class TelemetryReading: Model, @unchecked Sendable {
    static let schema = "telemetry_readings"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "device_id")
    var device: IoTDevice

    @Field(key: "metric_kind")
    var metricKind: String

    @Field(key: "value")
    var value: Double

    @Timestamp(key: "recorded_at", on: .none)
    var recordedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        deviceID: IoTDevice.IDValue,
        metricKind: String,
        value: Double,
        recordedAt: Date
    ) {
        self.id = id
        self.$device.id = deviceID
        self.metricKind = metricKind
        self.value = value
        self.recordedAt = recordedAt
    }
}
