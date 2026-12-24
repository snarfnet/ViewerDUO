import SwiftUI
import UIKit
#if canImport(Translation)
import Translation
#endif

/// The dictionaries installed on the device.
struct DictionaryView: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController { UIReferenceLibraryViewController(term: term) }
    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}

extension View {
    /// The system's translation sheet; nothing before iOS 17.4.
    @ViewBuilder
    func translating(_ text: Binding<String?>) -> some View {
        #if canImport(Translation)
        if #available(iOS 17.4, *) {
            translationPresentation(isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } }),
                                    text: text.wrappedValue ?? "")
        } else {
            self
        }
        #else
        self
        #endif
    }
}
