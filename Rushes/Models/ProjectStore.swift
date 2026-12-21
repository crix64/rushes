// Rushes/Models/ProjectStore.swift
// Enregistre les projets dans Documents/Projects/<id>/project.json, médias dans <id>/media/.

import Foundation
import Observation

@MainActor
@Observable
final class ProjectStore {
    private(set) var projects: [Project] = []

    let root: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("Projects", isDirectory: true)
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
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var loaded: [Project] = []
        for dir in dirs {
            let url = dir.appendingPathComponent("project.json")
            guard let data = try? Data(contentsOf: url),
                  let project = try? decoder.decode(Project.self, from: data) else { continue }
            loaded.append(project)
        }
        projects = loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func project(_ id: UUID) -> Project? {
        projects.first { $0.id == id }
    }

    // MARK: Écriture

    func createProject() -> Project {
        let project = Project(name: "Projet \(projects.count + 1)")
        save(project)
        return project
    }

    func save(_ project: Project) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: directory(for: project.id), withIntermediateDirectories: true)
            let data = try encoder.encode(project)
            try data.write(to: fileURL(for: project.id), options: .atomic)
        } catch {
            print("Rushes – échec d'enregistrement : \(error)")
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
            print("Rushes – échec de duplication : \(error)")
            return
        }
        copy.id = newID
        copy.name += " (copie)"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        save(copy)
    }
}
