import Foundation
import Vision
import AppKit

enum OnDeviceImageDescriber {
	static func describeImage(
		at url: URL,
		mode: DescriptionMode,
		accessibilityStyle: AccessibilityStyle
	) async throws -> String {
		try await withCheckedThrowingContinuation { continuation in
			DispatchQueue.global(qos: .userInitiated).async {
				do {
					let description: String
					switch mode {
						case .fastLabels:
							description = try describeWithFastLabels(at: url)
						case .detailedCaption:
							description = try describeWithDetailedCaption(at: url)
						case .accessibilityDescription:
							description = try describeForAccessibility(at: url, style: accessibilityStyle)
					}
					continuation.resume(returning: description)
				} catch {
					continuation.resume(throwing: error)
				}
			}
		}
	}
	
	private static func describeWithFastLabels(at url: URL) throws -> String {
		let results = try classifyImage(at: url)
		guard !results.isEmpty else {
			return "I could not confidently identify objects in this image."
		}
		
		let labels = results.map(\.0)
		let summary: String
		if labels.count == 1 {
			summary = "This image most likely contains \(labels[0])."
		} else if labels.count == 2 {
			summary = "This image most likely contains \(labels[0]) and \(labels[1])."
		} else {
			summary = "This image most likely contains \(labels.dropLast().joined(separator: ", ")), and \(labels.last!)."
		}
		
		let confidenceLine = results
			.map { "\($0.0) (\($0.1)%)" }
			.joined(separator: ", ")
		
		return "\(summary)\nTop matches: \(confidenceLine)"
	}
	
	private static func describeWithDetailedCaption(at url: URL) throws -> String {
		if let localCaption = try OptionalCoreMLCaptioner.captionIfAvailable(imageAt: url) {
			return "\(localCaption)\nModel: local Core ML caption model."
		}
		
		let labels = try classifyImage(at: url)
		let textSnippets = try detectText(at: url)
		let faceCount = try detectFaceCount(at: url)
		let humanCount = try detectHumanCount(at: url)
		let barcodePayloads = try detectBarcodes(at: url)
		let colorHint = dominantColorHint(at: url)
		
		var lines: [String] = []
		
		if let primary = labels.first?.0 {
			lines.append("Likely scene: \(primary).")
		} else {
			lines.append("I could not identify a dominant scene with high confidence.")
		}
		
		if humanCount > 0 {
			lines.append(humanCount == 1 ? "Detected one person." : "Detected approximately \(humanCount) people.")
		}
		
		if faceCount > 0 {
			lines.append(faceCount == 1 ? "Detected one visible face." : "Detected \(faceCount) visible faces.")
		}
		
		if !textSnippets.isEmpty {
			lines.append("Visible text: \(textSnippets.joined(separator: " | ")).")
		}
		
		if !barcodePayloads.isEmpty {
			lines.append("Barcode/QR content: \(barcodePayloads.joined(separator: ", ")).")
		}
		
		if let colorHint {
			lines.append("Dominant color tone: \(colorHint).")
		}
		
		if !labels.isEmpty {
			let topMatches = labels
				.map { "\($0.0) (\($0.1)%)" }
				.joined(separator: ", ")
			lines.append("Top visual matches: \(topMatches)")
		}
		
		lines.append("Model: Apple Vision on-device analysis.")
		
		return lines.joined(separator: "\n")
	}
	
	private static func describeForAccessibility(at url: URL, style: AccessibilityStyle) throws -> String {
		if let localCaption = try OptionalCoreMLCaptioner.captionIfAvailable(imageAt: url) {
			return localCaption
		}
		
		let labels = try classifyImage(at: url)
		let textSnippets = try detectText(at: url)
		let faceCount = try detectFaceCount(at: url)
		let humanCount = try detectHumanCount(at: url)
		let barcodePayloads = try detectBarcodes(at: url)
		let colorHint = dominantColorHint(at: url)
		
		var sentences: [String] = []
		
		if let primary = labels.first?.0 {
			if labels.count > 1 {
				let secondary = labels.dropFirst().map(\.0)
				let context = secondary.joined(separator: ", ")
				sentences.append("Primary subject appears to be \(primary), with additional visual cues of \(context).")
			} else {
				sentences.append("Primary subject appears to be \(primary).")
			}
		} else {
			sentences.append("Scene is not confidently classifiable, but key visible elements are summarized below.")
		}
		
		var compositionBits: [String] = []
		if humanCount > 0 {
			compositionBits.append(humanCount == 1 ? "one person" : "about \(humanCount) people")
		}
		
		if faceCount > 0 && faceCount != humanCount {
			compositionBits.append(faceCount == 1 ? "one clearly visible face" : "\(faceCount) clearly visible faces")
		}
		
		if let colorHint {
			compositionBits.append("\(colorHint) overall color tone")
		}
		
		if !compositionBits.isEmpty {
			sentences.append("Composition includes \(compositionBits.joined(separator: ", ")).")
		}
		
		if !textSnippets.isEmpty {
			sentences.append("Readable on-image text includes: \(textSnippets.joined(separator: " | ")).")
		}
		
		if !barcodePayloads.isEmpty {
			sentences.append("Detected barcode or QR payload: \(barcodePayloads.joined(separator: ", ")).")
		}
		
		if style == .shortAltText {
			var shortParts: [String] = []
			if let primary = labels.first?.0 {
				shortParts.append("Image of \(primary)")
			} else {
				shortParts.append("Image with unclear primary subject")
			}
			
			if humanCount > 0 {
				shortParts.append(humanCount == 1 ? "one person" : "\(humanCount) people")
			}
			
			if let firstText = textSnippets.first {
				shortParts.append("text: \(firstText)")
			}
			
			return shortParts.joined(separator: ", ") + "."
		}
		
		if sentences.count == 1, let first = sentences.first { return first }
		return sentences.joined(separator: " ")
	}
	
	private static func classifyImage(at url: URL) throws -> [(String, Int)] {
		let request = VNClassifyImageRequest()
		let handler = VNImageRequestHandler(url: url)
		try handler.perform([request])
		
		return (request.results ?? [])
			.filter { $0.confidence >= 0.08 }
			.prefix(4)
			.map { observation in
				let label = observation.identifier.replacingOccurrences(of: "_", with: " ")
				let confidence = Int((observation.confidence * 100).rounded())
				return (label, confidence)
			}
	}
	
	private static func detectText(at url: URL) throws -> [String] {
		let request = VNRecognizeTextRequest()
		request.recognitionLevel = .accurate
		request.usesLanguageCorrection = true
		request.minimumTextHeight = 0.02
		
		let handler = VNImageRequestHandler(url: url)
		try handler.perform([request])
		
		let text = (request.results ?? [])
			.compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
			.filter { !$0.isEmpty }
		
		return Array(text.prefix(3))
	}
	
	private static func detectFaceCount(at url: URL) throws -> Int {
		let request = VNDetectFaceRectanglesRequest()
		let handler = VNImageRequestHandler(url: url)
		try handler.perform([request])
		return request.results?.count ?? 0
	}
	
	private static func detectHumanCount(at url: URL) throws -> Int {
		let request = VNDetectHumanRectanglesRequest()
		let handler = VNImageRequestHandler(url: url)
		try handler.perform([request])
		return request.results?.count ?? 0
	}
	
	private static func detectBarcodes(at url: URL) throws -> [String] {
		let request = VNDetectBarcodesRequest()
		let handler = VNImageRequestHandler(url: url)
		try handler.perform([request])
		
		let results = (request.results ?? [])
			.compactMap { $0.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
			.filter { !$0.isEmpty }
		return Array(results.prefix(2))
	}
	
	private static func dominantColorHint(at url: URL) -> String? {
		guard
			let image = NSImage(contentsOf: url),
			let data = image.tiffRepresentation,
			let ciImage = CIImage(data: data)
		else {
			return nil
		}
		
		let extentVector = CIVector(x: ciImage.extent.origin.x, y: ciImage.extent.origin.y, z: ciImage.extent.size.width, w: ciImage.extent.size.height)
		guard
			let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ciImage, kCIInputExtentKey: extentVector]),
			let outputImage = filter.outputImage
		else {
			return nil
		}
		
		var rgba = [UInt8](repeating: 0, count: 4)
		let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
		context.render(outputImage, toBitmap: &rgba, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
		
		let red = Double(rgba[0]) / 255.0
		let green = Double(rgba[1]) / 255.0
		let blue = Double(rgba[2]) / 255.0
		
		if red > 0.65 && green > 0.65 && blue > 0.65 { return "light / bright" }
		if red < 0.25 && green < 0.25 && blue < 0.25 { return "dark" }
		if red > green && red > blue { return "warm red/orange" }
		if green > red && green > blue { return "green" }
		if blue > red && blue > green { return "blue" }
		return "neutral / mixed"
	}
}
