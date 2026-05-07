import Fluent
import SQLKit
import Vapor

struct AddUniqueHardwareIdentifierToIoTDevice: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else {
            throw Abort(.internalServerError, reason: "Unique hardware identifier migration requires SQL database support.")
        }

        guard sql.dialect.name == "postgresql" else {
            return
        }

        try await sql.raw("""
            ALTER TABLE \(ident: IoTDevice.schema)
            ADD CONSTRAINT \(ident: "uq_iot_devices_hardware_identifier")
            UNIQUE (\(ident: "hardware_identifier"))
            """)
            .run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else {
            throw Abort(.internalServerError, reason: "Unique hardware identifier migration requires SQL database support.")
        }

        guard sql.dialect.name == "postgresql" else {
            return
        }

        try await sql.raw("""
            ALTER TABLE \(ident: IoTDevice.schema)
            DROP CONSTRAINT IF EXISTS \(ident: "uq_iot_devices_hardware_identifier")
            """)
            .run()
    }
}
