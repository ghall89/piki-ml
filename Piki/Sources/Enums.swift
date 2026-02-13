enum DescriptionMode: String, CaseIterable, Identifiable {
	case fastLabels
	case detailedCaption
	case accessibilityDescription
	
	var id: String { rawValue }
	
	var title: String {
		switch self {
			case .fastLabels:
				return "Fast"
			case .detailedCaption:
				return "Detailed"
			case .accessibilityDescription:
				return "Accessibility"
		}
	}
}

enum AccessibilityStyle: String, CaseIterable, Identifiable {
	case shortAltText
	case longDescription
	
	var id: String { rawValue }
	
	var title: String {
		switch self {
			case .shortAltText:
				return "Short alt text"
			case .longDescription:
				return "Long description"
		}
	}
}
