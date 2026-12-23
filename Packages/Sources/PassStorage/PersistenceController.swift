//
//  PersistenceController.swift
//  PassStorage
//
//  Created by Mingshen Sun on 12/28/24.
//  Copyright © 2024 Bob Sun. All rights reserved.
//

import CoreData

public final class PersistenceController: Sendable {
    static let modelName = "pass"

    public func viewContext() -> NSManagedObjectContext {
        container.viewContext
    }

    let container: NSPersistentContainer
    let repositoryURL: URL

    /// Without a model no store is loaded (an existing store file is left untouched); callers check `Globals.startupError`.
    public init(storeURL: URL = Globals.dbURL, repositoryURL: URL = Globals.repositoryURL, model: NSManagedObjectModel? = .sharedModel) {
        self.container = NSPersistentContainer(name: Self.modelName, managedObjectModel: model ?? NSManagedObjectModel())
        self.repositoryURL = repositoryURL
        let description = container.persistentStoreDescriptions.first
        description?.shouldMigrateStoreAutomatically = false
        description?.shouldInferMappingModelAutomatically = false
        description?.url = storeURL
        // Unsaved changes to entities that a rebuild of the index replaced are dropped instead of failing the next save.
        container.viewContext.mergePolicy = NSMergePolicy(merge: .mergeByPropertyStoreTrumpMergePolicyType)
        if model != nil {
            setup()
        }
    }

    func setup() {
        container.loadPersistentStores { _, error in
            if error != nil {
                self.reinitializePersistentStore()
            }
        }
    }

    func reinitializePersistentStore() {
        deletePersistentStore()
        container.loadPersistentStores { _, finalError in
            if let finalError {
                fatalError("Failed to load persistent stores: \(finalError.localizedDescription)")
            }
        }
        PasswordEntity.initPasswordEntityCoreData(url: repositoryURL, in: container.viewContext)
        try? container.viewContext.save()
    }

    func deletePersistentStore(inMemoryStore: Bool = false) {
        let coordinator = container.persistentStoreCoordinator

        guard let storeURL = container.persistentStoreDescriptions.first?.url else {
            return
        }
        do {
            let storeType: NSPersistentStore.StoreType = inMemoryStore ? .inMemory : .sqlite
            try coordinator.destroyPersistentStore(at: storeURL, type: storeType)
        } catch {
            fatalError("Failed to destroy persistent store: \(error)")
        }
    }

    /// A context for work off the main thread. Its changes win over those saved elsewhere in the meantime.
    func newBackgroundContext() -> NSManagedObjectContext {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        return context
    }

    public func save() {
        Self.save(viewContext())
    }

    static func save(_ context: NSManagedObjectContext) {
        if context.hasChanges {
            do {
                try context.save()
            } catch {
                fatalError("Failed to save changes: \(error)")
            }
        }
    }
}

extension NSManagedObjectModel {
    /// Never changed after loading, so every context may use it.
    public nonisolated(unsafe) static let sharedModel = passModel(in: .passStorageResources())

    static func passModel(in bundle: Bundle?) -> NSManagedObjectModel? {
        guard let url = bundle?.url(forResource: PersistenceController.modelName, withExtension: "momd") else {
            return nil
        }
        return NSManagedObjectModel(contentsOf: url)
    }
}

extension Bundle {
    static let passStorageResourcesName = "PassPackages_PassStorage.bundle"

    /// Looks where the generated `Bundle.module` looks, but returns `nil` instead of crashing when the bundle is missing.
    static func passStorageResources(
        in locations: [URL?] = [Bundle.main.resourceURL, Bundle(for: PersistenceController.self).resourceURL, Bundle.main.bundleURL]
    ) -> Bundle? {
        locations.lazy
            .compactMap { $0.flatMap { Bundle(url: $0.appendingPathComponent(passStorageResourcesName)) } }
            .first
    }
}
