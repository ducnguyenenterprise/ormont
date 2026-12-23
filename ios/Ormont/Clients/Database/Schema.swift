import GRDB

enum Schema {
  static func migrator() -> DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1") { db in
      try db.create(table: "account") { table in
        table.primaryKey("id", .blob)
        table.column("email", .text).notNull().unique()
        table.column("currency", .text).notNull()
        table.column("salt", .blob).notNull()
        table.column("memoryKib", .integer).notNull()
        table.column("iterations", .integer).notNull()
        table.column("parallelism", .integer).notNull()
        table.column("wrappedDataKey", .blob).notNull()
        table.column("server", .text)
        table.column("isSyncEnabled", .boolean).notNull()
        table.column("cursor", .integer).notNull()
        table.column("lastSyncedAt", .datetime)
        table.column("updatedAt", .integer).notNull()
        table.column("isDeleted", .boolean).notNull()
        table.column("seq", .integer).notNull()
        table.column("isDirty", .boolean).notNull()
      }
      try db.create(table: "expense") { table in
        table.column("accountID", .blob).notNull().references("account", onDelete: .cascade)
        table.column("id", .blob).notNull()
        table.column("title", .text).notNull()
        table.column("amountMinor", .integer).notNull()
        table.column("day", .text).notNull()
        table.column("categoryID", .blob).notNull()
        table.column("location", .text)
        table.column("notes", .text)
        table.column("createdAt", .datetime).notNull()
        table.column("updatedAt", .integer).notNull()
        table.column("isDeleted", .boolean).notNull()
        table.column("seq", .integer).notNull()
        table.column("isDirty", .boolean).notNull()
        table.primaryKey(["accountID", "id"])
      }
      try db.create(table: "category") { table in
        table.column("accountID", .blob).notNull().references("account", onDelete: .cascade)
        table.column("id", .blob).notNull()
        table.column("name", .text).notNull()
        table.column("symbol", .text).notNull()
        table.column("color", .text).notNull()
        table.column("updatedAt", .integer).notNull()
        table.column("isDeleted", .boolean).notNull()
        table.column("seq", .integer).notNull()
        table.column("isDirty", .boolean).notNull()
        table.primaryKey(["accountID", "id"])
      }
    }
    return migrator
  }
}
