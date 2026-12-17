import Foundation
import AppKit
import Observation

struct Move: Sendable {
    let from: URL
    let to: URL
}

/// Lo necesario para deshacer una operación (⌘Z, como en Windows y en el Finder).
struct UndoRecord: Sendable {
    let title: String
    var moves: [Move] = []      // se deshace moviendo `to` → `from`
    var trashed: [Move] = []    // se deshace sacando de la papelera
    var created: [URL] = []     // se deshace mandándolo a la papelera
    var isEmpty: Bool { moves.isEmpty && trashed.isEmpty && created.isEmpty }
}

struct FileJob: Identifiable {
    let id = UUID()
    let title: String
    var done: Int
    var total: Int
    var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
}

enum ConflictChoice { case replace, keepBoth, skip, merge }
enum PlanMode: Sendable { case normal, replace, merge }

struct PlanItem: Sendable {
    let src: URL
    let dst: URL
    let mode: PlanMode
}

struct ExecResult: Sendable {
    var moves: [Move] = []
    var trashed: [Move] = []
    var created: [URL] = []
    var errors: [String] = []
}

/// Todas las operaciones que modifican el disco pasan por acá:
/// corren en segundo plano, muestran progreso, preguntan en los conflictos
/// (con "Combinar" carpetas, que el Finder no ofrece) y quedan en la pila de deshacer.
@MainActor
@Observable
final class OperationCenter {
    static let shared = OperationCenter()

    var jobs: [FileJob] = []
    private(set) var undoStack: [UndoRecord] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var undoTitle: String { undoStack.last?.title ?? L("Deshacer") }

    // MARK: Copiar / mover

    func transfer(_ sources: [URL], to dest: URL, move: Bool, completion: (([URL]) -> Void)? = nil) {
        let fm = FileManager.default
        let destStd = dest.standardizedFileURL
        var plan: [PlanItem] = []
        var applyAll: ConflictChoice? = nil

        for src in sources {
            let s = src.standardizedFileURL
            if destStd.path == s.path || destStd.path.hasPrefix(s.path + "/") {
                alert(move ? L("No se puede mover “%@” dentro de sí misma.", s.lastPathComponent) : L("No se puede copiar “%@” dentro de sí misma.", s.lastPathComponent))
                continue
            }
            var dst = destStd.appendingPathComponent(s.lastPathComponent)
            if s.deletingLastPathComponent().path == destStd.path {
                // Misma carpeta: mover no hace nada; copiar crea "nombre copia".
                if move { continue }
                plan.append(PlanItem(src: s, dst: FileOps.copyURL(for: dst), mode: .normal))
                continue
            }
            guard fm.fileExists(atPath: dst.path) else {
                plan.append(PlanItem(src: s, dst: dst, mode: .normal))
                continue
            }
            let bothDirs = FileOps.isDirectory(s) && FileOps.isDirectory(dst)
            var choice: ConflictChoice
            if let all = applyAll {
                choice = all
                if choice == .merge && !bothDirs { choice = .keepBoth }
            } else {
                let (c, toAll) = askConflict(src: s, dst: dst, bothDirs: bothDirs, multiple: sources.count > 1)
                choice = c
                if toAll { applyAll = c }
            }
            switch choice {
            case .skip:
                continue
            case .keepBoth:
                dst = FileOps.uniqueURL(for: dst)
                plan.append(PlanItem(src: s, dst: dst, mode: .normal))
            case .replace:
                plan.append(PlanItem(src: s, dst: dst, mode: .replace))
            case .merge:
                plan.append(PlanItem(src: s, dst: dst, mode: bothDirs ? .merge : .replace))
            }
        }
        guard !plan.isEmpty else { return }

        let job = FileJob(title: move ? L("Moviendo %@", Fmt.items(plan.count)) : L("Copiando %@", Fmt.items(plan.count)), done: 0, total: plan.count)
        jobs.append(job)
        let jobID = job.id
        let finalPlan = plan

        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> ExecResult in
                OperationCenter.execute(finalPlan, move: move) { done in
                    Task { @MainActor in OperationCenter.shared.updateJob(jobID, done: done) }
                }
            }.value
            self.jobs.removeAll { $0.id == jobID }
            self.pushUndo(UndoRecord(title: move ? L("Deshacer mover") : L("Deshacer copiar"),
                                     moves: result.moves, trashed: result.trashed, created: result.created))
            self.showErrors(result.errors)
            WindowRegistry.shared.refreshAll()
            completion?(finalPlan.map(\.dst))
        }
    }

    private func updateJob(_ id: UUID, done: Int) {
        if let i = jobs.firstIndex(where: { $0.id == id }) { jobs[i].done = done }
    }

    nonisolated static func execute(_ plan: [PlanItem], move: Bool, progress: @escaping @Sendable (Int) -> Void) -> ExecResult {
        var r = ExecResult()
        let fm = FileManager.default
        for (i, item) in plan.enumerated() {
            do {
                switch item.mode {
                case .normal:
                    try transferOne(item.src, item.dst, move: move, r: &r)
                case .replace:
                    // Lo reemplazado va a la papelera (no se borra): se puede recuperar.
                    var out: NSURL?
                    try fm.trashItem(at: item.dst, resultingItemURL: &out)
                    if let t = out as URL? { r.trashed.append(Move(from: item.dst, to: t)) }
                    try transferOne(item.src, item.dst, move: move, r: &r)
                case .merge:
                    try merge(item.src, into: item.dst, move: move, r: &r)
                }
            } catch {
                r.errors.append("\(item.src.lastPathComponent): \(error.localizedDescription)")
            }
            progress(i + 1)
        }
        return r
    }

    nonisolated private static func transferOne(_ src: URL, _ dst: URL, move: Bool, r: inout ExecResult) throws {
        let fm = FileManager.default
        if move {
            try fm.moveItem(at: src, to: dst)
            r.moves.append(Move(from: src, to: dst))
        } else {
            try fm.copyItem(at: src, to: dst)
            r.created.append(dst)
        }
    }

    /// Combina carpetas como Windows: lo que no existe se agrega; si un archivo
    /// se repite, se guarda con otro nombre ("(2)") para no perder nada.
    nonisolated private static func merge(_ src: URL, into dst: URL, move: Bool, r: inout ExecResult) throws {
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [])
        for child in children {
            let target = dst.appendingPathComponent(child.lastPathComponent)
            if fm.fileExists(atPath: target.path) {
                if child.lastPathComponent == ".DS_Store" {
                    if move { try? fm.removeItem(at: child) }
                    continue
                }
                if FileOps.isDirectory(child) && FileOps.isDirectory(target) {
                    try merge(child, into: target, move: move, r: &r)
                } else {
                    try transferOne(child, FileOps.uniqueURL(for: target), move: move, r: &r)
                }
            } else {
                try transferOne(child, target, move: move, r: &r)
            }
        }
        if move, let rest = try? fm.contentsOfDirectory(atPath: src.path), rest.isEmpty {
            try? fm.removeItem(at: src)
        }
    }

    // MARK: Papelera y eliminación

    func trash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if Prefs.confirmTrash {
            let a = NSAlert()
            a.messageText = urls.count == 1 ? L("¿Mover “%@” a la papelera?", urls[0].lastPathComponent) : L("¿Mover %d elementos a la papelera?", urls.count)
            a.addButton(withTitle: L("Mover a la papelera"))
            a.addButton(withTitle: L("Cancelar"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> ExecResult in
                var r = ExecResult()
                for u in urls {
                    do {
                        var out: NSURL?
                        try FileManager.default.trashItem(at: u, resultingItemURL: &out)
                        if let o = out as URL? { r.trashed.append(Move(from: u, to: o)) }
                    } catch {
                        r.errors.append("\(u.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                return r
            }.value
            self.pushUndo(UndoRecord(title: L("Deshacer mover a la papelera"), trashed: r.trashed))
            self.showErrors(r.errors)
            WindowRegistry.shared.refreshAll()
        }
    }

    func deletePermanently(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let a = NSAlert()
        a.alertStyle = .critical
        a.messageText = urls.count == 1 ? L("¿Eliminar “%@” definitivamente?", urls[0].lastPathComponent) : L("¿Eliminar %d elementos definitivamente?", urls.count)
        a.informativeText = L("No pasa por la papelera y no se puede deshacer.")
        a.addButton(withTitle: L("Eliminar"))
        a.addButton(withTitle: L("Cancelar"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Task {
            let errors = await Task.detached(priority: .userInitiated) { () -> [String] in
                var errs: [String] = []
                for u in urls {
                    do { try FileManager.default.removeItem(at: u) } catch { errs.append("\(u.lastPathComponent): \(error.localizedDescription)") }
                }
                return errs
            }.value
            self.showErrors(errors)
            WindowRegistry.shared.refreshAll()
        }
    }

    // MARK: Renombrar y crear

    /// Devuelve la nueva URL, o nil si no se renombró.
    @discardableResult
    func rename(_ url: URL, to rawName: String) -> URL? {
        let newName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != url.lastPathComponent else { return nil }
        if newName.contains("/") || newName.contains(":") || newName == "." || newName == ".." {
            alert(L("El nombre no puede contener “/” ni “:”."))
            return nil
        }
        var finalName = newName
        let oldExt = url.pathExtension
        let newExt = (newName as NSString).pathExtension
        if !FileOps.isDirectory(url), !oldExt.isEmpty, oldExt.lowercased() != newExt.lowercased() {
            let a = NSAlert()
            a.messageText = newExt.isEmpty ? L("¿Quitar la extensión “.%@”?", oldExt) : L("¿Cambiar la extensión de “.%@” a “.%@”?", oldExt, newExt)
            a.informativeText = L("Si cambiás la extensión, el archivo puede abrirse con otra app o dejar de abrirse.")
            a.addButton(withTitle: newExt.isEmpty ? L("Quitarla") : L("Usar .%@", newExt))
            a.addButton(withTitle: L("Conservar .%@", oldExt))
            if a.runModal() != .alertFirstButtonReturn {
                finalName = newName + "." + oldExt
            }
        }
        let dst = url.deletingLastPathComponent().appendingPathComponent(finalName)
        let fm = FileManager.default
        let caseOnly = dst.path.lowercased() == url.path.lowercased()
        if !caseOnly && fm.fileExists(atPath: dst.path) {
            alert(L("Ya existe un elemento llamado “%@” en esta carpeta.", finalName))
            return nil
        }
        do {
            if caseOnly {
                let tmp = url.deletingLastPathComponent().appendingPathComponent(".baqueano-\(UUID().uuidString)")
                try fm.moveItem(at: url, to: tmp)
                try fm.moveItem(at: tmp, to: dst)
            } else {
                try fm.moveItem(at: url, to: dst)
            }
        } catch {
            alert(L("No se pudo renombrar: %@", error.localizedDescription))
            return nil
        }
        pushUndo(UndoRecord(title: L("Deshacer cambio de nombre"), moves: [Move(from: url, to: dst)]))
        return dst
    }

    func createFolder(in dir: URL) -> URL? {
        let url = FileOps.uniqueURL(for: dir.appendingPathComponent(L("Nueva carpeta")))
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            alert(L("No se pudo crear la carpeta: %@", error.localizedDescription))
            return nil
        }
        pushUndo(UndoRecord(title: L("Deshacer nueva carpeta"), created: [url]))
        return url
    }

    func createTextFile(in dir: URL) -> URL? {
        let url = FileOps.uniqueURL(for: dir.appendingPathComponent(L("Nuevo documento.txt")))
        guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
            alert(L("No se pudo crear el documento."))
            return nil
        }
        pushUndo(UndoRecord(title: L("Deshacer nuevo documento"), created: [url]))
        return url
    }

    func duplicate(_ urls: [URL]) {
        let groups = Dictionary(grouping: urls) { $0.deletingLastPathComponent() }
        for (dir, items) in groups { transfer(items, to: dir, move: false) }
    }

    func compress(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let dir = first.deletingLastPathComponent()
        let single = urls.count == 1
        let zipURL = FileOps.uniqueURL(for: dir.appendingPathComponent(single ? first.lastPathComponent + ".zip" : L("Archivo.zip")))
        let job = FileJob(title: L("Comprimiendo…"), done: 0, total: 1)
        jobs.append(job)
        Task {
            let res = await Task.detached(priority: .userInitiated) { () -> (ok: Bool, output: String) in
                if single {
                    return FileOps.runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, zipURL.path])
                }
                return FileOps.runTool("/usr/bin/zip", ["-r", "-y", "-q", zipURL.path] + urls.map(\.lastPathComponent), cwd: dir)
            }.value
            self.jobs.removeAll { $0.id == job.id }
            if res.ok {
                self.pushUndo(UndoRecord(title: L("Deshacer comprimir"), created: [zipURL]))
            } else {
                self.alert(L("No se pudo comprimir: %@", res.output))
            }
            WindowRegistry.shared.refreshAll()
        }
    }

    // MARK: Deshacer

    private func pushUndo(_ rec: UndoRecord) {
        guard !rec.isEmpty else { return }
        undoStack.append(rec)
        if undoStack.count > 50 { undoStack.removeFirst() }
    }

    func undo() {
        guard let rec = undoStack.popLast() else { NSSound.beep(); return }
        Task {
            let errors = await Task.detached(priority: .userInitiated) { () -> [String] in
                let fm = FileManager.default
                var errs: [String] = []
                for u in rec.created.reversed() {
                    do { try fm.trashItem(at: u, resultingItemURL: nil) } catch { errs.append("\(u.lastPathComponent): \(error.localizedDescription)") }
                }
                for m in rec.moves.reversed() {
                    do {
                        try? fm.createDirectory(at: m.from.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.moveItem(at: m.to, to: m.from)
                    } catch { errs.append("\(m.to.lastPathComponent): \(error.localizedDescription)") }
                }
                for t in rec.trashed.reversed() {
                    do { try fm.moveItem(at: t.to, to: t.from) } catch { errs.append("\(t.from.lastPathComponent): \(error.localizedDescription)") }
                }
                return errs
            }.value
            self.showErrors(errors)
            WindowRegistry.shared.refreshAll()
        }
    }

    // MARK: Diálogos

    private func askConflict(src: URL, dst: URL, bothDirs: Bool, multiple: Bool) -> (ConflictChoice, Bool) {
        let a = NSAlert()
        a.messageText = L("Ya existe “%@” en el destino", dst.lastPathComponent)
        if bothDirs {
            a.informativeText = L("Combinar: se agregan los archivos a la carpeta existente; si alguno se repite se guarda con otro nombre, así no se pierde nada.\nReemplazar: la carpeta vieja va a la papelera.")
        } else {
            a.informativeText = L("Origen: %@\nDestino: %@\n\nSi reemplazás, el archivo viejo va a la papelera.", describe(src), describe(dst))
        }
        var choices: [ConflictChoice] = []
        if bothDirs { a.addButton(withTitle: L("Combinar")); choices.append(.merge) }
        a.addButton(withTitle: L("Reemplazar")); choices.append(.replace)
        a.addButton(withTitle: L("Conservar ambos")); choices.append(.keepBoth)
        a.addButton(withTitle: L("Omitir")); choices.append(.skip)
        a.buttons.last?.keyEquivalent = "\u{1b}"
        if multiple {
            a.showsSuppressionButton = true
            a.suppressionButton?.title = L("Hacer lo mismo con los siguientes conflictos")
        }
        let resp = a.runModal()
        let idx = resp.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        let choice = choices.indices.contains(idx) ? choices[idx] : .skip
        return (choice, a.suppressionButton?.state == .on)
    }

    private func describe(_ url: URL) -> String {
        let item = FileItem.make(url)
        return L("%@ — modificado %@", Fmt.size(item?.size), Fmt.date(item?.modified))
    }

    func alert(_ text: String) {
        let a = NSAlert()
        a.messageText = text
        a.runModal()
    }

    private func showErrors(_ errors: [String]) {
        guard !errors.isEmpty else { return }
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = errors.count == 1 ? L("Hubo un problema") : L("Hubo %d problemas", errors.count)
        a.informativeText = errors.prefix(10).joined(separator: "\n") + (errors.count > 10 ? "\n…" : "")
        a.runModal()
    }
}
