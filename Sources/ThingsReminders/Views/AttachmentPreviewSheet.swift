import AppKit
import SwiftUI
import ThingsRemindersCore

struct AttachmentPreviewSheet: View {
    let attachment: TaskAttachment
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var image: NSImage?
    @State private var zoom: CGFloat = 1

    private var pixelSize: CGSize {
        guard let image else { return .zero }
        if let rep = image.representations.max(by: {
            ($0.pixelsWide * $0.pixelsHigh) < ($1.pixelsWide * $1.pixelsHigh)
        }) {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.55)
            preview
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(ThingsTheme.canvasBackground)
        .onAppear {
            image = NSImage(contentsOf: url)
        }
        .dismissOnOutsideClick()
        .onExitCommand {
            dismiss()
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ThingsTheme.accentBlue)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if image != nil {
                    Text("\(Int(pixelSize.width)) × \(Int(pixelSize.height)) 像素")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                zoom = max(0.5, zoom - 0.25)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .disabled(zoom <= 0.5)
            .help("缩小")

            Text("\(Int((zoom * 100).rounded()))%")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44)

            Button {
                zoom = min(4, zoom + 0.25)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .disabled(zoom >= 4)
            .help("放大")

            Button("适合窗口") {
                zoom = 1
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))

            Divider().frame(height: 18)

            Button("在预览中打开") {
                NSWorkspace.shared.open(url)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ThingsTheme.accentBlue)

            Button("完成") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(ThingsTheme.accentBlue)
            .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
    }

    @ViewBuilder
    private var preview: some View {
        if let image {
            GeometryReader { proxy in
                let pixels = pixelSize
                let fitScale = min(
                    proxy.size.width / max(1, pixels.width),
                    proxy.size.height / max(1, pixels.height),
                    1
                )
                let scale = max(0.01, fitScale * zoom)
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(
                            width: pixels.width * scale,
                            height: pixels.height * scale
                        )
                        .frame(
                            minWidth: proxy.size.width,
                            minHeight: proxy.size.height
                        )
                }
                .background(Color.black.opacity(0.14))
            }
        } else {
            ContentUnavailableView(
                "无法预览图片",
                systemImage: "photo.badge.exclamationmark",
                description: Text("文件可能已移动或损坏")
            )
        }
    }
}
