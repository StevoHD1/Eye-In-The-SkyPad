import HaishinKit
import SwiftUI

/// Small camera preview so the person on the iPad can check their framing.
/// Drag to move it to any corner; double-tap to change its size.
struct SelfViewOverlay: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var sender: ReturnFeedSender

    @AppStorage("selfView.corner") private var cornerRaw = Corner.bottomTrailing.rawValue
    @AppStorage("selfView.large") private var isLarge = false
    @State private var dragOffset: CGSize = .zero

    enum Corner: Int {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var alignment: Alignment {
            switch self {
            case .topLeading: return .topLeading
            case .topTrailing: return .topTrailing
            case .bottomLeading: return .bottomLeading
            case .bottomTrailing: return .bottomTrailing
            }
        }
    }

    private var corner: Corner { Corner(rawValue: cornerRaw) ?? .bottomTrailing }

    var body: some View {
        GeometryReader { geometry in
            let width: CGFloat = isLarge ? 400 : 240
            preview(width: width)
                .offset(dragOffset)
                .gesture(
                    DragGesture(coordinateSpace: .named("selfViewArea"))
                        .onChanged { dragOffset = $0.translation }
                        .onEnded { value in
                            snap(value: value, in: geometry.size)
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.spring) { isLarge.toggle() }
                }
                .padding(20)
                .padding(.top, corner == .topLeading || corner == .topTrailing ? 70 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
        }
        .coordinateSpace(.named("selfViewArea"))
    }

    private func preview(width: CGFloat) -> some View {
        let camera = store.settings.returnFeed.camera
        let isLive = sender.state.isLive
        return MTHKViewRepresentable(previewSource: sender, videoGravity: .resizeAspectFill)
            .scaleEffect(x: camera.mirrorSelfView ? -1 : 1, y: 1)
            .frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isLive ? Color.red : Color.white.opacity(0.4), lineWidth: isLive ? 3 : 1)
            )
            .overlay(alignment: .topLeading) {
                if isLive {
                    Text("ON AIR")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 4))
                        .padding(8)
                }
            }
            .shadow(radius: 8)
    }

    private func snap(value: DragGesture.Value, in size: CGSize) {
        // Work out where the preview's centre ended up and choose the nearest corner.
        let start = value.startLocation
        let end = CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height)
        let isLeft = end.x < size.width / 2
        let isTop = end.y < size.height / 2
        let newCorner: Corner = isTop
            ? (isLeft ? .topLeading : .topTrailing)
            : (isLeft ? .bottomLeading : .bottomTrailing)
        withAnimation(.spring) {
            cornerRaw = newCorner.rawValue
            dragOffset = .zero
        }
    }
}
