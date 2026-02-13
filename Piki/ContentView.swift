import SwiftUI
import AppKit
import CoreML
import CoreImage
import UniformTypeIdentifiers
import Vision

struct ContentView: View {
    @State private var image: NSImage?
    @State private var imageDescription = "Drop an image to generate a description."
    @State private var isDropTargeted = false
    @State private var isProcessing = false
    @State private var mode: DescriptionMode = .detailedCaption
    @State private var accessibilityStyle: AccessibilityStyle = .longDescription
    @State private var lastImageURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            dropZone

            Picker("Description Mode", selection: $mode) {
                ForEach(DescriptionMode.allCases) { descriptionMode in
                    Text(descriptionMode.title).tag(descriptionMode)
                }
            }
            .pickerStyle(.segmented)

            if mode == .accessibilityDescription {
                Picker("Accessibility Output", selection: $accessibilityStyle) {
                    ForEach(AccessibilityStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
            }

            Text("Description")
                .font(.headline)

            Text(imageDescription)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.quaternary.opacity(0.25))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .textSelection(.enabled)
        }
        .padding()
        .frame(minWidth: 560, minHeight: 500)
        .onChange(of: mode) {
            guard let lastImageURL else {
                return
            }
            Task { await analyzeImage(at: lastImageURL) }
        }
        .onChange(of: accessibilityStyle) {
            guard mode == .accessibilityDescription, let lastImageURL else {
                return
            }
            Task { await analyzeImage(at: lastImageURL) }
        }
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.45),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 8])
                )
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.06))
                )

            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 34))
                            .foregroundStyle(.secondary)
                        Text("Drag and drop an image")
                            .font(.title3)
                        Text("PNG, JPG, HEIC and other standard formats")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if isProcessing {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Analyzing...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted, perform: handleDrop(providers:))
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }

        provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
            guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }

            Task { @MainActor in
                lastImageURL = url
            }
            Task { await analyzeImage(at: url) }
        }

        return true
    }

    @MainActor
    private func analyzeImage(at url: URL) async {
        isProcessing = true
        image = NSImage(contentsOf: url)

        do {
            imageDescription = try await OnDeviceImageDescriber.describeImage(
                at: url,
                mode: mode,
                accessibilityStyle: accessibilityStyle
            )
        } catch {
            imageDescription = "Could not analyze the image: \(error.localizedDescription)"
        }

        isProcessing = false
    }
}





#if DEBUG
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
#endif
