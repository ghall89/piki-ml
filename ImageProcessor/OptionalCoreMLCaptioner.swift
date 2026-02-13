import CoreML
import AppKit

enum OptionalCoreMLCaptioner {
	static func captionIfAvailable(imageAt url: URL) throws -> String? {
		guard let modelURL = Bundle.main.url(forResource: "ImageCaptioner", withExtension: "mlmodelc") else {
			return nil
		}
		
		let model = try MLModel(contentsOf: modelURL)
		guard
			let imageInput = model.modelDescription.inputDescriptionsByName.first(where: { $0.value.type == .image }),
			let image = NSImage(contentsOf: url),
			let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
			let constraint = imageInput.value.imageConstraint
		else {
			return nil
		}
		
		let options: [MLFeatureValue.ImageOption: Any] = [:]
		let imageValue = try MLFeatureValue(cgImage: cgImage, constraint: constraint, options: options)
		let provider = try MLDictionaryFeatureProvider(dictionary: [imageInput.key: imageValue])
		let prediction = try model.prediction(from: provider)
		
		if let value = prediction.featureValue(for: "caption")?.stringValue, !value.isEmpty {
			return value
		}
		
		if let value = prediction.featureValue(for: "text")?.stringValue, !value.isEmpty {
			return value
		}
		
		for output in model.modelDescription.outputDescriptionsByName where output.value.type == .string {
			if let value = prediction.featureValue(for: output.key)?.stringValue, !value.isEmpty {
				return value
			}
		}
		
		return nil
	}
}
