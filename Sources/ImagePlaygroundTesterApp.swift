import SwiftUI
import ImagePlayground
import AppKit
import UniformTypeIdentifiers
import ImageIO

// MARK: - Data Models

struct GeneratedResult: Codable, Identifiable {
    let id: UUID
    let prompt: String
    let style: String
    let timestamp: Date
    let success: Bool
    let errorMessage: String?
    let imagePath: String?

    init(id: UUID = UUID(), prompt: String, style: String, timestamp: Date = Date(), success: Bool, errorMessage: String? = nil, imagePath: String? = nil) {
        self.id = id
        self.prompt = prompt
        self.style = style
        self.timestamp = timestamp
        self.success = success
        self.errorMessage = errorMessage
        self.imagePath = imagePath
    }
}

struct PromptHistoryItem: Codable, Identifiable {
    let id: UUID
    let prompt: String
    var notes: String
    var lastUsed: Date
    var useCount: Int
    var successCount: Int
    var failureCount: Int

    init(id: UUID = UUID(), prompt: String, notes: String = "", lastUsed: Date = Date(), useCount: Int = 1, successCount: Int = 0, failureCount: Int = 0) {
        self.id = id
        self.prompt = prompt
        self.notes = notes
        self.lastUsed = lastUsed
        self.useCount = useCount
        self.successCount = successCount
        self.failureCount = failureCount
    }

    var successRate: Double {
        let total = successCount + failureCount
        guard total > 0 else { return 0 }
        return Double(successCount) / Double(total)
    }
}

enum BatchStatus: String, Codable {
    case pending, running, success, failed, cancelled
}

struct BatchTestItem: Identifiable {
    let id: UUID
    let prompt: String
    let style: String
    var status: BatchStatus
    var result: GeneratedResult?

    init(id: UUID = UUID(), prompt: String, style: String, status: BatchStatus = .pending, result: GeneratedResult? = nil) {
        self.id = id
        self.prompt = prompt
        self.style = style
        self.status = status
        self.result = result
    }
}

enum ExportFormat: String, CaseIterable {
    case png = "PNG"
    case jpeg = "JPEG"
    case heic = "HEIC"

    var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        }
    }

    var fileExtension: String {
        rawValue.lowercased()
    }
}

enum RightPanelMode: String, CaseIterable {
    case single = "Single"
    case compare = "Compare"
    case gallery = "Gallery"
}

// MARK: - Data Manager

@MainActor
class DataManager: ObservableObject {
    static let shared = DataManager()

    @Published var promptHistory: [PromptHistoryItem] = []
    @Published var sessionResults: [GeneratedResult] = []

    private let fileManager = FileManager.default
    private var appSupportDir: URL {
        let paths = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ImagePlaygroundTester")
    }

    private var imagesDir: URL {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: Date())
        return appSupportDir.appendingPathComponent("images").appendingPathComponent(dateString)
    }

    private var historyFile: URL {
        appSupportDir.appendingPathComponent("prompt-history.json")
    }

    private var sessionFile: URL {
        appSupportDir.appendingPathComponent("session-results.json")
    }

    init() {
        ensureDirectoriesExist()
        loadData()
    }

    private func ensureDirectoriesExist() {
        try? fileManager.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: imagesDir, withIntermediateDirectories: true)
    }

    private func loadData() {
        // Load prompt history
        if let data = try? Data(contentsOf: historyFile),
           let history = try? JSONDecoder().decode([PromptHistoryItem].self, from: data) {
            promptHistory = history
        }

        // Load session results
        if let data = try? Data(contentsOf: sessionFile),
           let results = try? JSONDecoder().decode([GeneratedResult].self, from: data) {
            sessionResults = results
        }
    }

    func savePromptHistory() {
        if let data = try? JSONEncoder().encode(promptHistory) {
            try? data.write(to: historyFile)
        }
    }

    func saveSessionResults() {
        if let data = try? JSONEncoder().encode(sessionResults) {
            try? data.write(to: sessionFile)
        }
    }

    func recordPromptUse(prompt: String, notes: String, success: Bool) {
        if let index = promptHistory.firstIndex(where: { $0.prompt == prompt }) {
            promptHistory[index].lastUsed = Date()
            promptHistory[index].useCount += 1
            if success {
                promptHistory[index].successCount += 1
            } else {
                promptHistory[index].failureCount += 1
            }
            if !notes.isEmpty {
                promptHistory[index].notes = notes
            }
        } else {
            let item = PromptHistoryItem(
                prompt: prompt,
                notes: notes,
                successCount: success ? 1 : 0,
                failureCount: success ? 0 : 1
            )
            promptHistory.insert(item, at: 0)
        }
        savePromptHistory()
    }

    func saveImage(_ image: NSImage, for result: GeneratedResult) -> String? {
        ensureDirectoriesExist()
        let filename = "\(result.id.uuidString).png"
        let fileURL = imagesDir.appendingPathComponent(filename)

        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }

        do {
            try pngData.write(to: fileURL)
            return fileURL.path
        } catch {
            return nil
        }
    }

    func loadImage(from path: String) -> NSImage? {
        NSImage(contentsOfFile: path)
    }

    func addResult(_ result: GeneratedResult) {
        sessionResults.insert(result, at: 0)
        // Limit to 100 results
        if sessionResults.count > 100 {
            sessionResults = Array(sessionResults.prefix(100))
        }
        saveSessionResults()
    }

    func deleteHistoryItem(_ item: PromptHistoryItem) {
        promptHistory.removeAll { $0.id == item.id }
        savePromptHistory()
    }

    func clearHistory() {
        promptHistory.removeAll()
        savePromptHistory()
    }
}

// MARK: - App Entry Point

@main
struct ImagePlaygroundTesterApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 1200, height: 850)
    }
}

// MARK: - Main Content View

struct ContentView: View {
    @StateObject private var dataManager = DataManager()

    // Input state
    @State private var userInput: String = ""
    @State private var prompt: String = "A peaceful mountain landscape at sunset"
    @State private var includeBaseImage: Bool = false
    @State private var baseImageURL: URL?
    @State private var baseImagePreview: NSImage?
    @State private var selectedStyleName: String = "Illustration"

    // Generation state
    @State private var generatedImage: NSImage?
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var logs: [String] = []

    // UI state
    @State private var leftPanelTab: Int = 0
    @State private var rightPanelMode: RightPanelMode = .single
    @State private var isHistoryExpanded = true

    // Batch testing state
    @State private var batchPrompts: String = ""
    @State private var batchItems: [BatchTestItem] = []
    @State private var isBatchRunning = false
    @State private var batchProgress: Int = 0

    // Comparison state
    @State private var comparisonImages: [String: NSImage] = [:]
    @State private var isComparing = false

    // Export state
    @State private var exportFormat: ExportFormat = .png
    @State private var exportQuality: Double = 0.9

    // Gallery state
    @State private var selectedGalleryItem: GeneratedResult?
    @State private var galleryFilter: String = "All"

    let styleNames = ["Illustration", "Animation", "Sketch"]

    let presetPrompts: [(String, String, String)] = [
        ("Landscape", "Mountain scene", "Majestic mountain range at golden hour, snow-capped peaks, alpine meadow"),
        ("Ocean", "Beach scene", "Tropical beach with crystal clear turquoise water, palm trees, golden sand"),
        ("Forest", "Woodland scene", "Enchanted forest with sunbeams filtering through ancient trees, moss-covered path"),
        ("City", "Urban scene", "Futuristic city skyline at night, neon lights, flying vehicles"),
        ("Animal", "Wildlife", "Majestic lion resting on savanna rocks, golden sunset, African plains"),
        ("Fantasy", "Magical scene", "Floating islands in the sky with waterfalls, magical crystals, rainbow light"),
        ("Space", "Cosmic scene", "Vibrant nebula with swirling purple and blue gases, distant stars, planets"),
        ("Garden", "Floral scene", "Japanese zen garden with cherry blossoms, koi pond, stone lantern"),
        ("Abstract", "Artistic", "Flowing ribbons of color intertwining, geometric patterns, luminous orbs"),
        ("Portrait", "Character", "Friendly robot character with glowing eyes, metallic finish, whimsical design"),
    ]

    var body: some View {
        HSplitView {
            // Left panel
            leftPanel
                .frame(width: 400)

            // Right panel
            rightPanel
        }
    }

    // MARK: - Left Panel

    var leftPanel: some View {
        VStack(spacing: 0) {
            // Tab selector
            Picker("", selection: $leftPanelTab) {
                Text("Generate").tag(0)
                Text("Batch").tag(1)
            }
            .pickerStyle(.segmented)
            .padding()

            Divider()

            ScrollView {
                if leftPanelTab == 0 {
                    generateTab
                } else {
                    batchTab
                }
            }

            Divider()

            // History section (collapsible)
            historySection
        }
    }

    // MARK: - Generate Tab

    var generateTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Image Playground Tester")
                .font(.title)
                .fontWeight(.bold)

            // Notes section
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes (optional):")
                    .font(.headline)
                TextEditor(text: $userInput)
                    .font(.body)
                    .frame(height: 60)
                    .border(Color.blue.opacity(0.3))
                Text("For your reference - not sent to Image Playground")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Image prompt
            VStack(alignment: .leading, spacing: 8) {
                Text("Image Generation Prompt:")
                    .font(.headline)
                TextEditor(text: $prompt)
                    .font(.body)
                    .frame(height: 80)
                    .border(Color.gray.opacity(0.3))
                Text("This is sent to Image Playground")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            // Base image section
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Include Base Image", isOn: $includeBaseImage)
                    .font(.headline)

                if includeBaseImage {
                    Button("Select Image...") {
                        selectBaseImage()
                    }

                    if let preview = baseImagePreview {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 80)
                            .cornerRadius(8)

                        if let url = baseImageURL {
                            Text(url.lastPathComponent)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding()
            .background(Color.gray.opacity(0.05))
            .cornerRadius(8)

            // Style picker
            VStack(alignment: .leading, spacing: 8) {
                Text("Style:")
                    .font(.headline)
                Picker("Style", selection: $selectedStyleName) {
                    ForEach(styleNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Generate buttons
            HStack {
                Button(action: generateImage) {
                    HStack {
                        if isGenerating {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                        Text(isGenerating ? "Generating..." : "Generate")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isGenerating || prompt.isEmpty)
                .controlSize(.large)

                Button(action: compareAllStyles) {
                    HStack {
                        if isComparing {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                        Text("Compare All")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isGenerating || isComparing || prompt.isEmpty)
                .controlSize(.large)
            }

            Divider()

            // Sample prompts
            Text("Sample Prompts:")
                .font(.headline)

            Text("Click to load notes and image prompt")
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(spacing: 8) {
                ForEach(presetPrompts, id: \.0) { name, sampleInput, presetPrompt in
                    Button(action: {
                        userInput = sampleInput
                        prompt = presetPrompt
                    }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name)
                                    .fontWeight(.medium)
                                Text(sampleInput)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "arrow.right.circle")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
        .padding()
    }

    // MARK: - Batch Tab

    var batchTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Batch Testing")
                .font(.title)
                .fontWeight(.bold)

            Text("Enter one prompt per line:")
                .font(.headline)

            TextEditor(text: $batchPrompts)
                .font(.body)
                .frame(height: 150)
                .border(Color.gray.opacity(0.3))

            // Style for batch
            VStack(alignment: .leading, spacing: 8) {
                Text("Style for all prompts:")
                    .font(.headline)
                Picker("Style", selection: $selectedStyleName) {
                    ForEach(styleNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Batch controls
            HStack {
                Button(action: prepareBatch) {
                    Text("Prepare Queue")
                }
                .disabled(batchPrompts.isEmpty || isBatchRunning)

                Button(action: runBatch) {
                    HStack {
                        if isBatchRunning {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                        Text(isBatchRunning ? "Running..." : "Run Batch")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(batchItems.isEmpty || isBatchRunning)

                if isBatchRunning {
                    Button("Cancel") {
                        isBatchRunning = false
                    }
                    .foregroundColor(.red)
                }
            }

            // Progress
            if !batchItems.isEmpty {
                let completed = batchItems.filter { $0.status == .success || $0.status == .failed }.count
                Text("Progress: \(completed)/\(batchItems.count)")
                    .font(.caption)

                ProgressView(value: Double(completed), total: Double(batchItems.count))
            }

            Divider()

            // Batch queue
            Text("Queue:")
                .font(.headline)

            if batchItems.isEmpty {
                Text("No items in queue")
                    .foregroundColor(.secondary)
                    .font(.caption)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(batchItems) { item in
                            HStack {
                                statusIcon(for: item.status)
                                Text(item.prompt)
                                    .lineLimit(1)
                                    .font(.caption)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(statusBackground(for: item.status))
                            .cornerRadius(4)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }

            // Results summary
            if !batchItems.isEmpty {
                let successCount = batchItems.filter { $0.status == .success }.count
                let failCount = batchItems.filter { $0.status == .failed }.count

                HStack {
                    Label("\(successCount) passed", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Label("\(failCount) failed", systemImage: "xmark.circle.fill")
                        .foregroundColor(.red)
                }
                .font(.caption)
            }

            Spacer()
        }
        .padding()
    }

    // MARK: - History Section

    var historySection: some View {
        VStack(spacing: 0) {
            Button(action: { withAnimation { isHistoryExpanded.toggle() } }) {
                HStack {
                    Image(systemName: isHistoryExpanded ? "chevron.down" : "chevron.right")
                    Text("Prompt History (\(dataManager.promptHistory.count))")
                        .font(.headline)
                    Spacer()
                    if !dataManager.promptHistory.isEmpty {
                        Button("Clear") {
                            dataManager.clearHistory()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.gray.opacity(0.1))
            }
            .buttonStyle(.plain)

            if isHistoryExpanded {
                if dataManager.promptHistory.isEmpty {
                    Text("No history yet")
                        .foregroundColor(.secondary)
                        .font(.caption)
                        .padding()
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(dataManager.promptHistory) { item in
                                historyRow(item)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                    .frame(maxHeight: 180)
                }
            }
        }
    }

    func historyRow(_ item: PromptHistoryItem) -> some View {
        Button(action: {
            prompt = item.prompt
            userInput = item.notes
        }) {
            HStack {
                Circle()
                    .fill(successRateColor(item.successRate))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.prompt)
                        .lineLimit(1)
                        .font(.caption)
                    Text("\(item.useCount) uses, \(Int(item.successRate * 100))% success")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button(action: {
                    dataManager.deleteHistoryItem(item)
                }) {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundColor(.red.opacity(0.7))
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.gray.opacity(0.05))
            .cornerRadius(4)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Panel

    var rightPanel: some View {
        VStack(spacing: 16) {
            // Mode selector
            Picker("View Mode", selection: $rightPanelMode) {
                ForEach(RightPanelMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            // Content based on mode
            switch rightPanelMode {
            case .single:
                singleImageView
            case .compare:
                comparisonView
            case .gallery:
                galleryView
            }

            // Log display
            logView

            Spacer()
        }
        .padding()
    }

    // MARK: - Single Image View

    var singleImageView: some View {
        VStack(spacing: 16) {
            // Image display
            Group {
                if let image = generatedImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 400)
                        .background(Color.black.opacity(0.1))
                        .cornerRadius(12)
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                        .frame(maxWidth: .infinity, maxHeight: 400)
                        .overlay(
                            VStack(spacing: 8) {
                                Image(systemName: isGenerating ? "sparkles" : "photo")
                                    .font(.largeTitle)
                                Text(isGenerating ? "Generating..." : "No image yet")
                                if isGenerating {
                                    Text("Keep this window focused!")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                        .padding(.top, 4)
                                }
                            }
                            .foregroundColor(.gray)
                        )
                        .cornerRadius(12)
                }
            }

            // Export controls
            if generatedImage != nil {
                exportControls
            }

            // Error display
            if let error = errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text(error)
                        .foregroundColor(.red)
                }
                .padding()
                .background(Color.red.opacity(0.1))
                .cornerRadius(8)
            }
        }
    }

    // MARK: - Export Controls

    var exportControls: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Format:", selection: $exportFormat) {
                    ForEach(ExportFormat.allCases, id: \.self) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .frame(width: 150)

                if exportFormat != .png {
                    HStack {
                        Text("Quality:")
                        Slider(value: $exportQuality, in: 0.1...1.0)
                            .frame(width: 100)
                        Text("\(Int(exportQuality * 100))%")
                            .frame(width: 40)
                    }
                }

                Spacer()

                Button("Save Image...") {
                    saveImageWithFormat()
                }

                Button("Export Session...") {
                    exportSession()
                }
            }
        }
    }

    // MARK: - Comparison View

    var comparisonView: some View {
        VStack(spacing: 16) {
            if isComparing {
                ProgressView("Generating all styles...")
                    .padding()
            }

            if comparisonImages.isEmpty && !isComparing {
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.split.3x1")
                        .font(.largeTitle)
                        .foregroundColor(.gray)
                    Text("Click 'Compare All' to generate the same prompt in all 3 styles")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: 300)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(12)
            } else {
                HStack(spacing: 12) {
                    ForEach(styleNames, id: \.self) { style in
                        VStack {
                            Text(style)
                                .font(.headline)

                            if let image = comparisonImages[style] {
                                Image(nsImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxHeight: 250)
                                    .background(Color.black.opacity(0.1))
                                    .cornerRadius(8)
                            } else if isComparing {
                                ProgressView()
                                    .frame(height: 250)
                            } else {
                                Rectangle()
                                    .fill(Color.gray.opacity(0.2))
                                    .frame(height: 250)
                                    .cornerRadius(8)
                            }
                        }
                    }
                }

                if !comparisonImages.isEmpty {
                    HStack {
                        Button("Export All...") {
                            exportComparison()
                        }

                        Button("Clear") {
                            comparisonImages.removeAll()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Gallery View

    var galleryView: some View {
        VStack(spacing: 12) {
            // Filter
            HStack {
                Text("Filter:")
                Picker("Filter", selection: $galleryFilter) {
                    Text("All").tag("All")
                    ForEach(styleNames, id: \.self) { style in
                        Text(style).tag(style)
                    }
                    Text("Successful").tag("Success")
                    Text("Failed").tag("Failed")
                }
                .frame(width: 150)

                Spacer()

                Text("\(filteredResults.count) items")
                    .foregroundColor(.secondary)
            }

            if filteredResults.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.largeTitle)
                        .foregroundColor(.gray)
                    Text("No images in gallery")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: 300)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(12)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 12) {
                        ForEach(filteredResults) { result in
                            galleryThumbnail(result)
                        }
                    }
                }
                .frame(maxHeight: 350)
            }

            // Selected item preview
            if let selected = selectedGalleryItem,
               let path = selected.imagePath,
               let image = dataManager.loadImage(from: path) {
                Divider()
                HStack {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 150)
                        .cornerRadius(8)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(selected.prompt)
                            .font(.caption)
                            .lineLimit(3)
                        Text("Style: \(selected.style)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(selected.timestamp, style: .date)
                            .font(.caption2)
                            .foregroundColor(.secondary)

                        Button("Load to Editor") {
                            prompt = selected.prompt
                            selectedStyleName = selected.style
                            generatedImage = image
                            rightPanelMode = .single
                        }
                        .font(.caption)
                    }
                    Spacer()
                }
            }
        }
    }

    var filteredResults: [GeneratedResult] {
        dataManager.sessionResults.filter { result in
            switch galleryFilter {
            case "All": return result.imagePath != nil
            case "Success": return result.success
            case "Failed": return !result.success
            default: return result.style == galleryFilter && result.imagePath != nil
            }
        }
    }

    func galleryThumbnail(_ result: GeneratedResult) -> some View {
        Button(action: {
            selectedGalleryItem = result
        }) {
            VStack(spacing: 4) {
                if let path = result.imagePath, let image = dataManager.loadImage(from: path) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 100, height: 100)
                        .clipped()
                        .cornerRadius(8)
                } else {
                    Rectangle()
                        .fill(result.success ? Color.green.opacity(0.2) : Color.red.opacity(0.2))
                        .frame(width: 100, height: 100)
                        .overlay(
                            Image(systemName: result.success ? "checkmark" : "xmark")
                                .foregroundColor(result.success ? .green : .red)
                        )
                        .cornerRadius(8)
                }

                Text(result.style)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(4)
            .background(selectedGalleryItem?.id == result.id ? Color.blue.opacity(0.2) : Color.clear)
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Log View

    var logView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Log:")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    logs.removeAll()
                }
                .buttonStyle(.borderless)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(logs.indices, id: \.self) { index in
                            Text(logs[index])
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: logs.count) { _, _ in
                    if let last = logs.indices.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
            .frame(maxHeight: 150)
            .padding(8)
            .background(Color.black.opacity(0.05))
            .cornerRadius(8)
        }
    }

    // MARK: - Helper Functions

    func statusIcon(for status: BatchStatus) -> some View {
        Group {
            switch status {
            case .pending:
                Image(systemName: "circle")
                    .foregroundColor(.gray)
            case .running:
                ProgressView()
                    .scaleEffect(0.5)
            case .success:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            case .failed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.red)
            case .cancelled:
                Image(systemName: "minus.circle.fill")
                    .foregroundColor(.orange)
            }
        }
    }

    func statusBackground(for status: BatchStatus) -> Color {
        switch status {
        case .pending: return Color.gray.opacity(0.1)
        case .running: return Color.blue.opacity(0.1)
        case .success: return Color.green.opacity(0.1)
        case .failed: return Color.red.opacity(0.1)
        case .cancelled: return Color.orange.opacity(0.1)
        }
    }

    func successRateColor(_ rate: Double) -> Color {
        if rate >= 0.7 { return .green }
        if rate >= 0.4 { return .yellow }
        return .red
    }

    func selectBaseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            baseImageURL = url
            baseImagePreview = NSImage(contentsOf: url)
            log("Selected base image: \(url.lastPathComponent)")
        }
    }

    func log(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        logs.append("[\(timestamp)] \(message)")
    }

    // MARK: - Generation Functions

    @MainActor
    func generateImage() {
        isGenerating = true
        errorMessage = nil

        activateApp()

        log("=== Starting Generation ===")
        log("Notes: \(userInput)")
        log("Image Prompt: \(prompt)")
        log("Style: \(selectedStyleName)")
        log("Include Base Image: \(includeBaseImage)")
        if includeBaseImage, let url = baseImageURL {
            log("Base Image: \(url.lastPathComponent)")
        }

        Task {
            try? await Task.sleep(for: .milliseconds(100))
            activateApp()

            do {
                guard #available(macOS 15.4, *) else {
                    log("ERROR: Requires macOS 15.4+")
                    errorMessage = "Image Playground requires macOS 15.4 or newer"
                    isGenerating = false
                    return
                }

                log("Creating ImageCreator...")
                let creator = try await ImageCreator()

                log("Available styles: \(creator.availableStyles)")

                var concepts: [ImagePlaygroundConcept] = []

                if includeBaseImage, let url = baseImageURL {
                    if let imageConcept = ImagePlaygroundConcept.image(url) {
                        concepts.append(imageConcept)
                        log("Added image concept from: \(url.lastPathComponent)")
                    } else {
                        log("WARNING: Could not create image concept from URL")
                    }
                }

                concepts.append(.text(prompt))
                log("Added text concept: \(prompt)")
                log("Total concepts: \(concepts.count)")
                log("Requesting image generation...")
                log("Keep this window focused until complete!")

                activateApp()
                try? await Task.sleep(for: .milliseconds(100))

                var imageGenerated = false
                let resultImage = try await generateWithStyle(creator: creator, concepts: concepts, style: selectedStyleName)

                if let image = resultImage {
                    generatedImage = image
                    imageGenerated = true
                    log("SUCCESS: Image generated")

                    // Save result
                    var result = GeneratedResult(
                        prompt: prompt,
                        style: selectedStyleName,
                        success: true
                    )
                    if let path = dataManager.saveImage(image, for: result) {
                        result = GeneratedResult(
                            id: result.id,
                            prompt: result.prompt,
                            style: result.style,
                            timestamp: result.timestamp,
                            success: true,
                            imagePath: path
                        )
                    }
                    dataManager.addResult(result)
                    dataManager.recordPromptUse(prompt: prompt, notes: userInput, success: true)
                }

                if !imageGenerated {
                    log("ERROR: No image was generated")
                    errorMessage = "No image was generated - prompt may have been rejected"

                    let result = GeneratedResult(
                        prompt: prompt,
                        style: selectedStyleName,
                        success: false,
                        errorMessage: errorMessage
                    )
                    dataManager.addResult(result)
                    dataManager.recordPromptUse(prompt: prompt, notes: userInput, success: false)
                }

            } catch {
                log("ERROR: \(error)")
                let parsedError = parseError(error)
                errorMessage = parsedError

                let result = GeneratedResult(
                    prompt: prompt,
                    style: selectedStyleName,
                    success: false,
                    errorMessage: parsedError
                )
                dataManager.addResult(result)
                dataManager.recordPromptUse(prompt: prompt, notes: userInput, success: false)
            }

            isGenerating = false
        }
    }

    @available(macOS 15.4, *)
    func generateWithStyle(creator: ImageCreator, concepts: [ImagePlaygroundConcept], style: String) async throws -> NSImage? {
        switch style {
        case "Animation":
            for try await createdImage in creator.images(for: concepts, style: .animation, limit: 1) {
                log("Image received! Size: \(createdImage.cgImage.width)x\(createdImage.cgImage.height)")
                return NSImage(cgImage: createdImage.cgImage, size: NSSize(width: createdImage.cgImage.width, height: createdImage.cgImage.height))
            }
        case "Sketch":
            for try await createdImage in creator.images(for: concepts, style: .sketch, limit: 1) {
                log("Image received! Size: \(createdImage.cgImage.width)x\(createdImage.cgImage.height)")
                return NSImage(cgImage: createdImage.cgImage, size: NSSize(width: createdImage.cgImage.width, height: createdImage.cgImage.height))
            }
        default:
            for try await createdImage in creator.images(for: concepts, style: .illustration, limit: 1) {
                log("Image received! Size: \(createdImage.cgImage.width)x\(createdImage.cgImage.height)")
                return NSImage(cgImage: createdImage.cgImage, size: NSSize(width: createdImage.cgImage.width, height: createdImage.cgImage.height))
            }
        }
        return nil
    }

    func activateApp() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        for window in NSApplication.shared.windows {
            window.orderFrontRegardless()
        }
    }

    // MARK: - Comparison Functions

    @MainActor
    func compareAllStyles() {
        isComparing = true
        comparisonImages.removeAll()
        errorMessage = nil
        rightPanelMode = .compare

        activateApp()
        log("=== Starting Style Comparison ===")
        log("Prompt: \(prompt)")

        Task {
            do {
                guard #available(macOS 15.4, *) else {
                    log("ERROR: Requires macOS 15.4+")
                    errorMessage = "Image Playground requires macOS 15.4 or newer"
                    isComparing = false
                    return
                }

                let creator = try await ImageCreator()
                var concepts: [ImagePlaygroundConcept] = [.text(prompt)]

                if includeBaseImage, let url = baseImageURL {
                    if let imageConcept = ImagePlaygroundConcept.image(url) {
                        concepts.insert(imageConcept, at: 0)
                    }
                }

                for style in styleNames {
                    guard isComparing else {
                        log("Comparison cancelled")
                        break
                    }

                    log("Generating \(style)...")
                    activateApp()
                    try? await Task.sleep(for: .milliseconds(200))

                    if let image = try await generateWithStyle(creator: creator, concepts: concepts, style: style) {
                        comparisonImages[style] = image
                        log("\(style) complete")

                        var result = GeneratedResult(
                            prompt: prompt,
                            style: style,
                            success: true
                        )
                        if let path = dataManager.saveImage(image, for: result) {
                            result = GeneratedResult(
                                id: result.id,
                                prompt: result.prompt,
                                style: result.style,
                                timestamp: result.timestamp,
                                success: true,
                                imagePath: path
                            )
                        }
                        dataManager.addResult(result)
                    }
                }

                log("Comparison complete")
                dataManager.recordPromptUse(prompt: prompt, notes: userInput, success: !comparisonImages.isEmpty)

            } catch {
                log("ERROR: \(error)")
                errorMessage = parseError(error)
            }

            isComparing = false
        }
    }

    // MARK: - Batch Functions

    func prepareBatch() {
        let prompts = batchPrompts
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        batchItems = prompts.map { prompt in
            BatchTestItem(prompt: prompt, style: selectedStyleName)
        }

        log("Prepared batch with \(batchItems.count) items")
    }

    @MainActor
    func runBatch() {
        guard !batchItems.isEmpty else { return }

        isBatchRunning = true
        batchProgress = 0

        activateApp()
        log("=== Starting Batch Run ===")

        Task {
            do {
                guard #available(macOS 15.4, *) else {
                    log("ERROR: Requires macOS 15.4+")
                    errorMessage = "Image Playground requires macOS 15.4 or newer"
                    isBatchRunning = false
                    return
                }

                let creator = try await ImageCreator()

                for index in batchItems.indices {
                    guard isBatchRunning else {
                        // Mark remaining as cancelled
                        for i in index..<batchItems.count {
                            if batchItems[i].status == .pending {
                                batchItems[i].status = .cancelled
                            }
                        }
                        break
                    }

                    batchItems[index].status = .running
                    let item = batchItems[index]

                    log("Processing: \(item.prompt)")
                    activateApp()
                    try? await Task.sleep(for: .milliseconds(300))

                    let concepts: [ImagePlaygroundConcept] = [.text(item.prompt)]

                    do {
                        if let image = try await generateWithStyle(creator: creator, concepts: concepts, style: item.style) {
                            batchItems[index].status = .success

                            var result = GeneratedResult(
                                prompt: item.prompt,
                                style: item.style,
                                success: true
                            )
                            if let path = dataManager.saveImage(image, for: result) {
                                result = GeneratedResult(
                                    id: result.id,
                                    prompt: result.prompt,
                                    style: result.style,
                                    timestamp: result.timestamp,
                                    success: true,
                                    imagePath: path
                                )
                            }
                            batchItems[index].result = result
                            dataManager.addResult(result)
                            dataManager.recordPromptUse(prompt: item.prompt, notes: "", success: true)

                            log("Success: \(item.prompt)")
                        } else {
                            batchItems[index].status = .failed
                            let result = GeneratedResult(
                                prompt: item.prompt,
                                style: item.style,
                                success: false,
                                errorMessage: "No image generated"
                            )
                            batchItems[index].result = result
                            dataManager.addResult(result)
                            dataManager.recordPromptUse(prompt: item.prompt, notes: "", success: false)

                            log("Failed: \(item.prompt)")
                        }
                    } catch {
                        batchItems[index].status = .failed
                        let result = GeneratedResult(
                            prompt: item.prompt,
                            style: item.style,
                            success: false,
                            errorMessage: parseError(error)
                        )
                        batchItems[index].result = result
                        dataManager.addResult(result)
                        dataManager.recordPromptUse(prompt: item.prompt, notes: "", success: false)

                        log("Error on \(item.prompt): \(error)")
                    }

                    batchProgress = index + 1
                }

                let successCount = batchItems.filter { $0.status == .success }.count
                let failCount = batchItems.filter { $0.status == .failed }.count
                log("=== Batch Complete: \(successCount) passed, \(failCount) failed ===")

            } catch {
                log("Batch error: \(error)")
                errorMessage = parseError(error)
            }

            isBatchRunning = false
        }
    }

    // MARK: - Export Functions

    func saveImageWithFormat() {
        guard let image = generatedImage else { return }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [exportFormat.utType]
        savePanel.nameFieldStringValue = "generated-image.\(exportFormat.fileExtension)"

        savePanel.begin { result in
            if result == .OK, let url = savePanel.url {
                saveImageToURL(image, url: url, format: exportFormat, quality: exportQuality)
            }
        }
    }

    func saveImageToURL(_ image: NSImage, url: URL, format: ExportFormat, quality: Double) {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            log("Failed to get image data")
            return
        }

        var imageData: Data?

        switch format {
        case .png:
            imageData = bitmap.representation(using: .png, properties: [:])
        case .jpeg:
            imageData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
        case .heic:
            imageData = createHEICData(from: bitmap, quality: quality)
        }

        if let data = imageData {
            do {
                try data.write(to: url)
                log("Image saved to: \(url.path) (\(format.rawValue))")
            } catch {
                log("Failed to save image: \(error.localizedDescription)")
            }
        } else {
            log("Failed to encode image as \(format.rawValue)")
        }
    }

    func createHEICData(from bitmap: NSBitmapImageRep, quality: Double) -> Data? {
        guard let cgImage = bitmap.cgImage else { return nil }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else {
            // HEIC not supported, fall back to PNG
            log("HEIC not supported on this system, using PNG")
            return bitmap.representation(using: .png, properties: [:])
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]

        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)

        if CGImageDestinationFinalize(destination) {
            return data as Data
        }

        return nil
    }

    func exportComparison() {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.folder]
        savePanel.nameFieldStringValue = "comparison"
        savePanel.canCreateDirectories = true

        savePanel.begin { result in
            if result == .OK, let url = savePanel.url {
                do {
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

                    for (style, image) in comparisonImages {
                        let fileURL = url.appendingPathComponent("\(style.lowercased()).\(exportFormat.fileExtension)")
                        saveImageToURL(image, url: fileURL, format: exportFormat, quality: exportQuality)
                    }

                    log("Comparison exported to: \(url.path)")
                } catch {
                    log("Export error: \(error.localizedDescription)")
                }
            }
        }
    }

    func exportSession() {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let timestamp = dateFormatter.string(from: Date())
        let defaultName = "imageplayground-\(timestamp).zip"

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.zip]
        savePanel.nameFieldStringValue = defaultName

        savePanel.begin { result in
            if result == .OK, let zipURL = savePanel.url {
                createExportZip(at: zipURL)
            }
        }
    }

    func createExportZip(at zipURL: URL) {
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        do {
            try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)

            // Save generated image
            if let image = generatedImage,
               let tiffData = image.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiffData),
               let pngData = bitmap.representation(using: .png, properties: [:]) {
                let imageURL = tempDir.appendingPathComponent("generated-image.png")
                try pngData.write(to: imageURL)
            }

            // Save comparison images
            for (style, image) in comparisonImages {
                if let tiffData = image.tiffRepresentation,
                   let bitmap = NSBitmapImageRep(data: tiffData),
                   let pngData = bitmap.representation(using: .png, properties: [:]) {
                    let imageURL = tempDir.appendingPathComponent("comparison-\(style.lowercased()).png")
                    try pngData.write(to: imageURL)
                }
            }

            // Copy base image if used
            if includeBaseImage, let baseURL = baseImageURL {
                let destURL = tempDir.appendingPathComponent("base-image-\(baseURL.lastPathComponent)")
                try? fileManager.copyItem(at: baseURL, to: destURL)
            }

            // Save logs
            let logsText = logs.joined(separator: "\n")
            let logsURL = tempDir.appendingPathComponent("log.txt")
            try logsText.write(to: logsURL, atomically: true, encoding: .utf8)

            // Create summary
            let dateFormatter = ISO8601DateFormatter()
            let summary: [String: Any] = [
                "exportedAt": dateFormatter.string(from: Date()),
                "notes": userInput,
                "prompt": prompt,
                "style": selectedStyleName,
                "includeBaseImage": includeBaseImage,
                "baseImageFilename": baseImageURL?.lastPathComponent ?? "",
                "hasGeneratedImage": generatedImage != nil,
                "comparisonStyles": Array(comparisonImages.keys),
                "errorMessage": errorMessage ?? "",
                "generatedImageSize": generatedImage.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? ""
            ]
            let summaryData = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
            let summaryURL = tempDir.appendingPathComponent("summary.json")
            try summaryData.write(to: summaryURL)

            // Human-readable summary
            let readableSummary = """
            Image Playground Test Session
            ==============================
            Exported: \(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .long))

            SETTINGS
            --------
            Style: \(selectedStyleName)
            Include Base Image: \(includeBaseImage ? "Yes" : "No")
            \(includeBaseImage && baseImageURL != nil ? "Base Image: \(baseImageURL!.lastPathComponent)" : "")

            NOTES
            -----
            \(userInput.isEmpty ? "(none)" : userInput)

            PROMPT
            ------
            \(prompt)

            RESULT
            ------
            \(generatedImage != nil ? "Image generated successfully" : "No image generated")
            \(errorMessage.map { "Error: \($0)" } ?? "")
            \(generatedImage.map { "Image size: \(Int($0.size.width))x\(Int($0.size.height))" } ?? "")
            \(!comparisonImages.isEmpty ? "Comparison images: \(comparisonImages.keys.joined(separator: ", "))" : "")

            FILES IN THIS EXPORT
            --------------------
            - summary.txt (this file)
            - summary.json (machine-readable)
            - log.txt (full activity log)
            \(generatedImage != nil ? "- generated-image.png" : "")
            \(includeBaseImage && baseImageURL != nil ? "- base-image-\(baseImageURL!.lastPathComponent)" : "")
            \(comparisonImages.keys.map { "- comparison-\($0.lowercased()).png" }.joined(separator: "\n"))
            """
            let readableURL = tempDir.appendingPathComponent("summary.txt")
            try readableSummary.write(to: readableURL, atomically: true, encoding: .utf8)

            // Create zip
            let coordinator = NSFileCoordinator()
            var error: NSError?
            coordinator.coordinate(readingItemAt: tempDir, options: .forUploading, error: &error) { zippedURL in
                try? fileManager.moveItem(at: zippedURL, to: zipURL)
            }

            if let error = error {
                log("Export error: \(error.localizedDescription)")
            } else {
                log("Exported session to: \(zipURL.lastPathComponent)")
            }

            try? fileManager.removeItem(at: tempDir)

        } catch {
            log("Export error: \(error.localizedDescription)")
        }
    }

    func parseError(_ error: Error) -> String {
        let errorString = String(describing: error)

        if errorString.contains("notSupported") {
            return "Image generation not supported on this device (requires Apple Silicon + Apple Intelligence)"
        } else if errorString.contains("unavailable") {
            return "Image generation service unavailable"
        } else if errorString.contains("creationCancelled") {
            return "Generation was cancelled"
        } else if errorString.contains("unsupportedLanguage") {
            return "Unsupported language in prompt"
        } else if errorString.contains("backgroundCreationForbidden") {
            return "Cannot generate images when app is in background"
        } else if errorString.contains("creationFailed") {
            return "Creation failed - prompt may contain restricted content"
        }

        return "Error: \(error.localizedDescription)"
    }
}
