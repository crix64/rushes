// RushesMac/Model/MacProjectStore.swift
// Projets enregistrés dans ~/Library/Application Support/Rushes/Projects/<id>/ (project.json + media/).

import Foundation
import Combine

@MainActor
final class MacProjectStore: ObservableObject {
    @Published private(set) var projects: [Project] = []

    let root: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = support
            .appendingPathComponent("Rushes", isDirectory: true)
            .appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        load()
    }

    // MARK: Chemins

    func directory(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func mediaDirectory(for id: UUID) -> URL {
        let dir = directory(for: id).appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func fileURL(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("project.json")
    }

    // MARK: Lecture

    func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var loaded: [Project] = []
        for dir in dirs {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("project.json")),
                  let p = try? decoder.decode(Project.self, from: data) else { continue }
            loaded.append(p)
        }
        projects = loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func project(_ id: UUID) -> Project? {
        projects.first { $0.id == id }
    }

    // MARK: Écriture

    func createProject() -> Project {
        var project = Project(name: "Projet \(projects.count + 1)")
        project.aspect = .landscape16x9
        save(project)
        return project
    }

    func save(_ project: Project) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: directory(for: project.id), withIntermediateDirectories: true)
            try encoder.encode(project).write(to: fileURL(for: project.id), options: .atomic)
        } catch {
            NSLog("Rushes – échec d'enregistrement : \(error)")
        }
        if let i = projects.firstIndex(where: { $0.id == project.id }) {
            projects[i] = project
        } else {
            projects.append(project)
        }
        projects.sort { $0.updatedAt > $1.updatedAt }
    }

    func rename(_ id: UUID, to name: String) {
        guard var p = project(id) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        p.name = trimmed
        p.updatedAt = Date()
        save(p)
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: directory(for: id))
        projects.removeAll { $0.id == id }
    }

    func duplicate(_ id: UUID) {
        guard var copy = project(id) else { return }
        let newID = UUID()
        do {
            try FileManager.default.copyItem(at: directory(for: id), to: directory(for: newID))
        } catch {
            NSLog("Rushes – échec de duplication : \(error)")
            return
        }
        copy.id = newID
        copy.name += " (copie)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        save(copy)
    }
}
