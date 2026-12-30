import SwiftUI

struct TagFilterBar: View {
    let tags: [String]
    @Binding var selectedTag: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                pill(title: "全部", isSelected: selectedTag == nil) {
                    selectedTag = nil
                }
                ForEach(tags, id: \.self) { tag in
                    pill(title: "#\(tag)", isSelected: selectedTag?.caseInsensitiveCompare(tag) == .orderedSame) {
                        if selectedTag?.caseInsensitiveCompare(tag) == .orderedSame {
                            selectedTag = nil
                        } else {
                            selectedTag = tag
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 4)
            .appScrollBarStyle(.hidden)
        }
    }

    private func pill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? ThingsTheme.accentBlue : Color.secondary.opacity(0.11))
                )
        }
        .buttonStyle(.plain)
    }
}
