//
//  PasswordEntryFactory.swift
//  passAutoFillExtensionTests
//

import CoreData
import PassServices
import PassStorage

final class PasswordEntryFactory {
    private let controller = PersistenceController.forUnitTests()

    func entry(_ path: String, isSynced: Bool = true) -> PasswordTableEntry {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let entity = PasswordEntity.insert(name: name, path: path, isDir: false, into: controller.viewContext())
        entity.isSynced = isSynced
        return PasswordTableEntry(entity)
    }

    func entries(_ paths: String...) -> [PasswordTableEntry] {
        paths.map { entry($0) }
    }
}
