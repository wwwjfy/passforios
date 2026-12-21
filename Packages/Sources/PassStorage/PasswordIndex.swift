//
//  PasswordIndex.swift
//  PassStorage
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import CoreData
import Foundation
import PassCore

/// The Core Data index of the password files, derived from the repository's working tree.
///
/// Every method runs on the queue of the view context, so it can be called from any thread. The returned entities belong
/// to the view context: read them on the main thread.
public final class PasswordIndex {
    private let persistence: PersistenceController
    let context: NSManagedObjectContext

    public init(persistence: PersistenceController) {
        self.persistence = persistence
        self.context = persistence.viewContext()
    }

    public var numberOfPasswords: Int {
        context.performAndWait { PasswordEntity.totalNumber(in: context) }
    }

    public func children(of parent: PasswordEntity?) -> [PasswordEntity] {
        context.performAndWait { PasswordEntity.fetch(by: parent, in: context) }
    }

    public func allPasswords() -> [PasswordEntity] {
        context.performAndWait { PasswordEntity.fetchAllPassword(in: context) }
    }

    public func unsyncedEntities() -> [PasswordEntity] {
        context.performAndWait { PasswordEntity.fetchUnsynced(in: context) }
    }

    public func entity(path: String) -> PasswordEntity? {
        context.performAndWait { PasswordEntity.fetch(by: path, in: context) }
    }

    public func nameAndPath(of entity: PasswordEntity) async -> (name: String, path: String) {
        nonisolated(unsafe) let entity = entity
        return await context.perform { (entity.name, entity.path) }
    }

    public func name(path: String) async -> String? {
        await context.perform { [context] in PasswordEntity.fetch(by: path, in: context)?.name }
    }

    public func contains(_ password: Password) -> Bool {
        context.performAndWait { PasswordEntity.exists(password: password, in: context) }
    }

    /// Returns the entity at `path`, or `nil` if it is not indexed (anymore).
    @discardableResult
    public func markUnsynced(path: String) -> PasswordEntity? {
        context.performAndWait {
            let entity = PasswordEntity.fetch(by: path, in: context)
            entity?.isSynced = false
            persistence.save()
            return entity
        }
    }

    /// Replaces the index with the password files found in `repositoryURL`.
    public func rebuild(from repositoryURL: URL) {
        context.performAndWait {
            PasswordEntity.deleteAll(in: context)
            persistence.save()
            PasswordEntity.initPasswordEntityCoreData(url: repositoryURL, in: context)
            persistence.save()
        }
    }

    public func deleteAll() {
        context.performAndWait {
            PasswordEntity.deleteAll(in: context)
            persistence.save()
        }
    }

    /// Inserts `password` and the directories above it that are not indexed yet; marks the existing ones unsynced.
    public func insert(_ password: Password) throws -> PasswordEntity? {
        try context.performAndWait {
            guard !PasswordEntity.exists(password: password, in: context) else {
                throw AppError.passwordDuplicated
            }

            var paths: [String] = []
            var path = password.path
            while !path.isEmpty {
                paths.append(path)
                path = (path as NSString).deletingLastPathComponent
            }

            var parentPasswordEntity: PasswordEntity?
            for (index, path) in paths.reversed().enumerated() {
                if index == paths.count - 1 {
                    let passwordEntity = PasswordEntity.insert(name: password.name, path: path, isDir: false, into: context)
                    passwordEntity.parent = parentPasswordEntity
                    parentPasswordEntity = passwordEntity
                } else if let passwordEntity = PasswordEntity.fetch(by: path, isDir: true, in: context) {
                    passwordEntity.isSynced = false
                    parentPasswordEntity = passwordEntity
                } else {
                    let name = (path as NSString).lastPathComponent
                    let passwordEntity = PasswordEntity.insert(name: name, path: path, isDir: true, into: context)
                    passwordEntity.parent = parentPasswordEntity
                    parentPasswordEntity = passwordEntity
                }
            }
            persistence.save()
            return parentPasswordEntity
        }
    }

    /// Deletes the entity at `path` and the ancestors it leaves empty.
    public func delete(path: String) {
        context.performAndWait {
            if let entity = PasswordEntity.fetch(by: path, in: context) {
                PasswordEntity.deleteRecursively(entity: entity, in: context)
            }
            persistence.save()
        }
    }
}
