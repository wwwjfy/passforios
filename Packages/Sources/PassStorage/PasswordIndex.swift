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
/// Lookups run on the queue of the view context, so they can be called from any thread. The returned entities belong to the
/// view context: read them on the main thread. Changes wait for a running `rebuild(from:)`, since it replaces all entities.
public final class PasswordIndex: Sendable {
    private let persistence: PersistenceController
    let context: NSManagedObjectContext
    @MainActor private var rebuildTask: Task<Void, Never>?

    public init(persistence: PersistenceController) {
        self.persistence = persistence
        self.context = persistence.viewContext()
    }

    public var numberOfPasswords: Int {
        context.performAndWait { PasswordEntity.totalNumber(in: context) }
    }

    public func children(of parent: PasswordEntity?) -> [PasswordEntity] {
        nonisolated(unsafe) let parent = parent
        return context.performAndWait { PasswordEntity.fetch(by: parent, in: context) }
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

    public nonisolated(nonsending) func nameAndPath(of entity: PasswordEntity) async -> (name: String, path: String) {
        nonisolated(unsafe) let entity = entity
        return await context.perform { (entity.name, entity.path) }
    }

    public func name(path: String) async -> String? {
        await context.perform { [context] in PasswordEntity.fetch(by: path, in: context)?.name }
    }

    @MainActor
    public func contains(_ password: Password) async -> Bool {
        await waitForRebuild()
        return PasswordEntity.exists(password: password, in: context)
    }

    /// Returns the entity at `path`, or `nil` if it is not indexed (anymore).
    @MainActor
    @discardableResult
    public func markUnsynced(path: String) async -> PasswordEntity? {
        await waitForRebuild()
        let entity = PasswordEntity.fetch(by: path, in: context)
        entity?.isSynced = false
        persistence.save()
        return entity
    }

    /// Replaces the index with the password files found in `repositoryURL`, on a background context. Lookups find the
    /// previous entities until all new ones are saved. Entities fetched before keep their values but are not indexed anymore.
    @MainActor
    public func rebuild(from repositoryURL: URL) async {
        await waitForRebuild()
        let task = Task { @MainActor in
            let context = persistence.newBackgroundContext()
            await context.perform {
                PasswordEntity.fetchAll(in: context).forEach(context.delete)
                PasswordEntity.initPasswordEntityCoreData(url: repositoryURL, in: context)
                PersistenceController.save(context)
            }
            rebuildTask = nil
        }
        rebuildTask = task
        await task.value
    }

    @MainActor
    public func deleteAll() async {
        await waitForRebuild()
        PasswordEntity.deleteAll(in: context)
        persistence.save()
    }

    /// Inserts `password` and the directories above it that are not indexed yet; marks the existing ones unsynced.
    @MainActor
    public func insert(_ password: Password) async throws -> PasswordEntity? {
        await waitForRebuild()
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

    /// Deletes the entity at `path` and the ancestors it leaves empty.
    @MainActor
    public func delete(path: String) async {
        await waitForRebuild()
        if let entity = PasswordEntity.fetch(by: path, in: context) {
            PasswordEntity.deleteRecursively(entity: entity, in: context)
        }
        persistence.save()
    }

    @MainActor
    private func waitForRebuild() async {
        while let rebuildTask {
            await rebuildTask.value
        }
    }
}
