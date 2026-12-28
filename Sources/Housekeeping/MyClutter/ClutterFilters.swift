import SwiftUI

/// A facet as a quiet menu chip inside the glass column ("Any size ⌄"). It lights up in amber while it narrows
/// the list. The menu holds a native inline picker, so VoiceOver and the keyboard work as with a pop-up button.
struct FacetMenu<Value: Hashable>: View {
    let name: String
    let symbol: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    var prefix = ""

    var body: some View {
        let title = options.first { $0.value == selection }?.title ?? ""
        let active = options.first?.value != selection
        Menu {
            Picker(name, selection: $selection) {
                ForEach(options, id: \.title) { Text($0.title).tag($0.value) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(prefix + (prefix.isEmpty ? title : title.lowercased()), systemImage: symbol)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(QuietChipStyle(active: active, showsDisclosure: true))
        .fixedSize()
        .accessibilityLabel(name)
        .accessibilityValue(title)
    }
}
