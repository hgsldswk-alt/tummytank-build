import SwiftUI
import UniformTypeIdentifiers

private struct TankFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    let bytes: Data

    init(_ bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw TankStorageError.invalid }
        self.bytes = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct BackupView: View {
    @EnvironmentObject private var store: TankStore
    @State private var exporting = false
    @State private var importing = false
    @State private var file: TankFile?
    @State private var format = UTType.json
    @State private var filename = ""
    @State private var busy = false
    @State private var pending: RestorePreview?
    @State private var conflict: RestoreConflict?
    @State private var confirm = false
    @State private var message: String?

    private var daily: [String] { store.backups.filter { !$0.hasPrefix("before-") } }
    private var recovery: [String] { store.backups.filter { $0.hasPrefix("before-") } }

    var body: some View {
        List {
            Section {
                Button { export(csv: false) } label: {
                    Label(L("导出完整备份"), systemImage: "square.and.arrow.up")
                }.disabled(store.unavailable)
                Button { importing = true } label: {
                    Label(L("从文件恢复"), systemImage: "square.and.arrow.down")
                }
                Button { export(csv: true) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(L("导出当前档案 CSV"), systemImage: "tablecells")
                        if !store.unavailable {
                            Text(F("导出档案：%@（%@）", store.data.displayTitle(for: store.profile),
                                   store.data.profileCode(for: store.profile.id)))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }.disabled(store.unavailable)
            } footer: {
                Text(L("完整备份包含所有档案。导出文件未加密，请保存在自己的设备或 iCloud 云盘。CSV 仅供查看。"))
                    .foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
            Section {
                if daily.isEmpty { Text(L("还没有本机备份")).foregroundStyle(.secondary) }
                ForEach(daily, id: \.self) { name in row(name, label: name) }
            } header: {
                Text(L("本机每日备份"))
            } footer: {
                Text(L("每天运行时自动备份，保留最近 7 份。恢复时保留本机的锁、图标和提醒。"))
                    .foregroundStyle(Color.abyss)
            }
            .listRowBackground(Color.foam)
            if !recovery.isEmpty {
                Section {
                    ForEach(recovery, id: \.self) { name in
                        let micros = Double(name.split(separator: "-")[1]) ?? 0
                        let date = Date(timeIntervalSince1970: micros / 1_000_000)
                        row(name, label: date.formatted(date: .numeric, time: .standard))
                    }
                } header: {
                    Text(L("恢复前的副本"))
                } footer: {
                    Text(L("每次恢复前单独保留一份，最多 3 份。"))
                        .foregroundStyle(Color.abyss)
                }
                .listRowBackground(Color.foam)
            }
        }
        .disabled(store.demo != nil || busy)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .tankPage().navigationTitle(L("备份与导出")).navigationBarTitleDisplayMode(.inline)
        .onAppear { if !store.unavailable { store.makeBackup() } }
        .fileExporter(isPresented: $exporting, document: file, contentType: format,
                      defaultFilename: filename) { result in
            file = nil
            if case .failure = result { message = L("导出失败，请重试。") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url: url)
            case .failure: message = L("无法读取备份，请检查文件。")
            }
        }
        .confirmationDialog(L("恢复将替换所有档案和记录"), isPresented: $confirm, titleVisibility: .visible) {
            Button(L("确认恢复"), role: .destructive) {
                if let pending { restore(pending) }
            }
            Button(L("取消"), role: .cancel) { pending = nil }
        } message: {
            if let pending { Text(summary(pending)) }
        }
        .alert(L("恢复将替换所有档案和记录"), isPresented: Binding(
            get: { conflict != nil }, set: { if !$0 { conflict = nil } }
        ), presenting: conflict) { change in
            Button(L("确认恢复"), role: .destructive) { restore(change.preview) }
            Button(L("取消"), role: .cancel) {}
        } message: { change in
            Text(F("预览后数据已变化，新增 %d 条记录。请重新确认。", change.added) + "\n" + summary(change.preview))
        }
        .alert(L("备份与导出"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(L("好")) { message = nil }
        } message: { Text(message ?? "") }
    }

    private func row(_ name: String, label: String) -> some View {
        Button { read(snapshot: name) } label: {
            HStack {
                Label(label, systemImage: "clock.arrow.circlepath")
                Spacer()
                Text(L("恢复")).font(.subheadline)
            }
        }
    }

    private func summary(_ preview: RestorePreview) -> String {
        F("备份中有 %d 个档案，%d 条记录。", preview.backup.profiles.count, preview.backup.logs.count)
    }

    private func export(csv: Bool) {
        busy = true
        let pro = store.pro
        let id = store.profile.id
        let code = store.data.profileCode(for: id)
        let date = Day.key(store.now, store.calendar)
        Task {
            defer { busy = false }
            do {
                let bytes = try await Task.detached {
                    if !csv { return try TankStorage.export() }
                    let data = try TankStorage.load()
                    guard data.activeProfile(pro: pro).id == id, data.profileCode(for: id) == code
                    else { throw TankStorageError.invalid }
                    return csvData(data.entries(for: id), days: data.days.filter { $0.profileID == id },
                                   profileCode: code)
                }.value
                guard !store.locked, !store.unavailable else { return }
                if csv && (store.pro != pro || store.profile.id != id || store.data.profileCode(for: id) != code) {
                    throw TankStorageError.invalid
                }
                filename = "TummyTank-" + (csv ? code + "-" : "") + date
                format = csv ? .commaSeparatedText : .json
                file = TankFile(bytes)
                exporting = true
            } catch { message = L("导出失败，请重试。") }
        }
    }

    private func read(url: URL? = nil, snapshot: String? = nil) {
        busy = true
        pending = nil
        Task {
            defer { busy = false }
            do {
                let backup = try await Task.detached {
                    if let url {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        return try TankStorage.preview(file: url)
                    }
                    guard let snapshot else { throw TankStorageError.invalid }
                    return try TankStorage.preview(snapshot: snapshot)
                }.value
                guard !store.locked else { return }
                pending = backup
                confirm = true
            } catch TankStorageError.tooLarge {
                message = L("备份过大，请选择较小的文件。")
            } catch TankStorageError.staleSnapshot {
                store.makeBackup()
                message = L("自动备份失败，请检查可用空间。")
            } catch { message = L("无法读取备份，请检查文件。") }
        }
    }

    private func restore(_ pending: RestorePreview) {
        self.pending = nil
        do {
            try store.restore(pending)
        } catch let change as RestoreConflict {
            Task { @MainActor in
                await Task.yield()
                if !store.locked { conflict = change }
            }
        } catch TankStorageError.staleSnapshot {
            store.makeBackup()
            message = L("自动备份失败，请检查可用空间。")
        } catch { message = L("恢复失败，原记录未变。") }
    }
}
