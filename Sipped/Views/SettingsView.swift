import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cans: [Can]
    @Query private var tags: [Tag]

    @State private var exportURL: URL?
    @State private var exportDocument: ZipExportDocument?
    @State private var exportError: String?
    @State private var showingExporter: Bool = false
    @State private var showingImporter: Bool = false
    @State private var importMessage: ImportMessage?

    private enum ImportMessage: Identifiable {
        case success(Int)
        case failure(String)

        var id: String {
            switch self {
            case .success(let n): "success-\(n)"
            case .failure(let s): "failure-\(s)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Cans")
                        Spacer()
                        Text("\(cans.count)").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                    HStack {
                        Text("Tags")
                        Spacer()
                        Text("\(tags.count)").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                } header: {
                    Text("Collection")
                        .foregroundStyle(Color.monsterGreen)
                        .padding(.bottom, 4)
                }

                Section {
                    Button(action: generateExport) {
                        Label("Generate ZIP Export", systemImage: "doc.zipper")
                            .foregroundStyle(Color.monsterGreen)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)

                    if let exportURL {
                        ShareLink(
                            item: exportURL,
                            preview: SharePreview("Sipped Collection", image: Image(systemName: "bolt.fill"))
                        ) {
                            Label("Share ZIP Export", systemImage: "square.and.arrow.up")
                                .foregroundStyle(Color.monsterGreen)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)

                        Button {
                            prepareFileExport(from: exportURL)
                        } label: {
                            Label("Save ZIP to Files", systemImage: "folder")
                                .foregroundStyle(Color.monsterGreen)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                    }
                } header: {
                    Text("Export")
                        .foregroundStyle(Color.monsterGreen)
                        .padding(.bottom, 4)
                } footer: {
                    Text("Exports a zip containing collection data, dates, tags, ratings, notes, and image files.")
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                }

                Section {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Import from ZIP", systemImage: "square.and.arrow.down")
                            .foregroundStyle(Color.monsterGreen)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
                } header: {
                    Text("Import")
                        .foregroundStyle(Color.monsterGreen)
                        .padding(.bottom, 4)
                } footer: {
                    Text("Imported cans are added to your collection. Tags are merged by name (case-insensitive).")
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                }

                if let exportError {
                    Section {
                        Text(exportError)
                            .foregroundStyle(.red)
                            .font(.footnote)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                    }
                }
            }
            .navigationTitle("Settings")
            .fileExporter(
                isPresented: $showingExporter,
                document: exportDocument,
                contentType: .sippedZip,
                defaultFilename: "sipped-collection.zip"
            ) { result in
                if case .failure(let error) = result {
                    exportError = error.localizedDescription
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.sippedZip, .json]) { result in
                handleImport(result)
            }
            .alert(item: $importMessage) { message in
                switch message {
                case .success(let count):
                    return Alert(
                        title: Text("Import complete"),
                        message: Text("Imported \(count) can\(count == 1 ? "" : "s")."),
                        dismissButton: .default(Text("OK"))
                    )
                case .failure(let detail):
                    return Alert(
                        title: Text("Import failed"),
                        message: Text(detail),
                        dismissButton: .default(Text("OK"))
                    )
                }
            }
        }
        .tint(.monsterGreen)
    }

    private func generateExport() {
        do {
            let url = try CollectionExporter.writeExportFile(cans: cans)
            exportURL = url
            prepareFileExport(from: url)
            exportError = nil
        } catch {
            exportError = error.localizedDescription
            exportURL = nil
        }
    }

    private func prepareFileExport(from url: URL) {
        do {
            exportDocument = ZipExportDocument(data: try Data(contentsOf: url))
            showingExporter = true
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessGranted = url.startAccessingSecurityScopedResource()
            defer { if accessGranted { url.stopAccessingSecurityScopedResource() } }
            do {
                let count = try CollectionImporter.importFile(at: url, context: modelContext, existingTags: tags)
                importMessage = .success(count)
            } catch {
                importMessage = .failure(error.localizedDescription)
            }
        case .failure(let error):
            importMessage = .failure(error.localizedDescription)
        }
    }
}

private struct ZipExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.sippedZip] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension UTType {
    static var sippedZip: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Can.self, Tag.self], inMemory: true)
}
