import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AppTheme {
    private static func dynamicColor(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1)
        })
    }

    static let brand = dynamicColor(light: (79, 70, 229), dark: (99, 102, 241)) // #4F46E5 / #6366F1
    static let brandViolet = dynamicColor(light: (124, 58, 237), dark: (139, 92, 246)) // #7C3AED / #8B5CF6
    static let brandGradient = LinearGradient(colors: [brand, brandViolet], startPoint: .leading, endPoint: .trailing)
    static let danger = dynamicColor(light: (225, 29, 72), dark: (251, 113, 133)) // #E11D48 / #FB7185
    static let emerald = dynamicColor(light: (5, 150, 105), dark: (52, 211, 153)) // #059669 / #34D399
    static let amber = dynamicColor(light: (217, 119, 6), dark: (251, 191, 36)) // #D97706 / #FBBF24

    static func pageBackground(_ isDark: Bool) -> Color {
        isDark ? Color(red: 11 / 255, green: 15 / 255, blue: 25 / 255) : Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
    }

    static func cardBackground(_ isDark: Bool) -> Color {
        isDark ? Color(red: 19 / 255, green: 26 / 255, blue: 42 / 255) : Color.white
    }

    static func subtleBackground(_ isDark: Bool) -> Color {
        isDark ? Color(red: 27 / 255, green: 36 / 255, blue: 56 / 255) : Color(red: 248 / 255, green: 250 / 255, blue: 252 / 255)
    }

    static func borderColor(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    static func dividerColor(_ isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06)
    }
}

struct InsetDivider: View {
    let isDark: Bool
    var inset: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(AppTheme.dividerColor(isDark))
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

struct SheetTopHeader<Trailing: View>: View {
    let leftTitle: String
    let onLeft: () -> Void
    let title: String
    let isDark: Bool
    let trailing: () -> Trailing

    init(
        leftTitle: String = t("取消"),
        onLeft: @escaping () -> Void,
        title: String,
        isDark: Bool,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.leftTitle = leftTitle
        self.onLeft = onLeft
        self.title = title
        self.isDark = isDark
        self.trailing = trailing
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                HStack {
                    Button(action: onLeft) {
                        if leftTitle.hasPrefix("‹ ") {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary.opacity(0.8))
                                .frame(width: 32, height: 32)
                                .background(AppTheme.subtleBackground(isDark))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(AppTheme.borderColor(isDark), lineWidth: 0.8))
                                .accessibilityLabel(String(leftTitle.dropFirst(2)))
                        } else {
                            Text(leftTitle)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.primary.opacity(0.6))
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    trailing()
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 16)

            Rectangle()
                .fill(AppTheme.dividerColor(isDark))
                .frame(height: 0.5)
        }
    }
}

extension SheetTopHeader where Trailing == EmptyView {
    init(
        leftTitle: String = t("取消"),
        onLeft: @escaping () -> Void,
        title: String,
        isDark: Bool
    ) {
        self.init(leftTitle: leftTitle, onLeft: onLeft, title: title, isDark: isDark) {
            EmptyView()
        }
    }
}

struct FormTextFieldBox: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let isDark: Bool
    var isSecure: Bool = false
    var initiallyRevealed: Bool = false
    var isMonospace: Bool = false
    var showEyeToggle: Bool = false
    var borderHighlight: Color? = nil
    var trailingLabelText: String? = nil
    var trailingLabelColor: Color = AppTheme.brand
    var trailingAction: (() -> Void)? = nil
    var keyboardType: UIKeyboardType = .default
    var submitLabel: SubmitLabel = .return
    var onSubmit: (() -> Void)? = nil

    @State private var revealed: Bool = false
    @State private var didApplyInitial: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.6))
                Spacer()
                if let trailingText = trailingLabelText, !trailingText.isEmpty {
                    if let action = trailingAction {
                        Button(action: action) {
                            Text(trailingText)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(trailingLabelColor)
                        }
                    } else {
                        Text(trailingText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(trailingLabelColor)
                    }
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    if text.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 14))
                            .foregroundColor(.primary.opacity(0.4))
                            .allowsHitTesting(false)
                    }
                    if isSecure && !revealed {
                        SecureField("", text: $text)
                            .font(isMonospace ? .system(size: 14, design: .monospaced) : .system(size: 14))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .submitLabel(submitLabel)
                            .onSubmit { onSubmit?() }
                    } else {
                        TextField("", text: $text)
                            .font(isMonospace ? .system(size: 14, design: .monospaced) : .system(size: 14))
                            .keyboardType(keyboardType)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .submitLabel(submitLabel)
                            .onSubmit { onSubmit?() }
                    }
                }
                if showEyeToggle {
                    Button {
                        revealed.toggle()
                    } label: {
                        Image(systemName: revealed ? "eye.slash" : "eye")
                            .font(.system(size: 15))
                            .foregroundColor(.primary.opacity(0.5))
                            .frame(width: 28, height: 28)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(AppTheme.cardBackground(isDark))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderHighlight ?? AppTheme.borderColor(isDark), lineWidth: borderHighlight != nil ? 1 : 0.8)
            )
        }
        .onAppear {
            if !didApplyInitial {
                didApplyInitial = true
                revealed = initiallyRevealed
            }
        }
    }
}

struct FormTextAreaBox: View {
    let label: String
    let placeholder: String
    @Binding var text: String
    let isDark: Bool
    var minHeight: CGFloat = 68

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.6))
                .padding(.horizontal, 4)

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 14))
                        .foregroundColor(.primary.opacity(0.4))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .font(.system(size: 14))
                    .svClearScrollBackground()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minHeight: minHeight)
            }
            .background(AppTheme.cardBackground(isDark))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(AppTheme.borderColor(isDark), lineWidth: 0.8)
            )
        }
    }
}

struct SearchBarField: View {
    let placeholder: String
    @Binding var text: String
    let isDark: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary.opacity(0.45))
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 12))
                        .foregroundColor(.primary.opacity(0.45))
                        .allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .font(.system(size: 12))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
            }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.primary.opacity(0.35))
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(AppTheme.cardBackground(isDark))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(AppTheme.borderColor(isDark), lineWidth: 0.8)
        )
    }
}

struct ItemAvatarView: View {
    let item: VaultItem

    var body: some View {
        switch item.type {
        case .login:
            let letter = String((item.title.trimmingCharacters(in: .whitespaces).first ?? "S")).uppercased()
            let palette: [Color] = [
                Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255),
                AppTheme.brand,
                Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255),
                AppTheme.emerald
            ]
            let code = Int(letter.unicodeScalars.first?.value ?? 83)
            RoundedRectangle(cornerRadius: 12)
                .fill(palette[code % palette.count])
                .frame(width: 40, height: 40)
                .overlay(
                    Text(letter)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                )
        case .card:
            RoundedRectangle(cornerRadius: 12)
                .fill(AppTheme.emerald.opacity(0.12))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: "creditcard")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(AppTheme.emerald)
                )
        case .note:
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.blue.opacity(0.12))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: "doc.text")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255))
                )
        case .identity:
            RoundedRectangle(cornerRadius: 12)
                .fill(AppTheme.amber.opacity(0.12))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(AppTheme.amber)
                )
        }
    }
}

struct ColorizedPasswordText: View {
    let password: String
    var fontSize: CGFloat = 16
    var isDark: Bool = true

    var body: some View {
        password.reduce(Text("")) { partial, ch in
            let color: Color
            if ch.isNumber {
                color = isDark
                    ? Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255) // sky-400
                    : Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255) // sky-600
            } else if !ch.isLetter {
                color = isDark
                    ? Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255) // amber-400
                    : Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255) // amber-600
            } else {
                color = isDark ? .white : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255)
            }
            return partial + Text(String(ch)).foregroundColor(color)
        }
        .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ExportFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .data] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - iOS 15+ Compatibility Helpers (zero compromise on iOS 16+)

enum SvSheetStyle {
    case large
    case mediumAndLarge
    case compact(CGFloat)
    case fitContent(allowExpand: Bool = true)
}

private struct SvSheetMeasuredHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

struct SvCompatNavigationContainer<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }
}

private struct LegacySheetDetentsConfigurator: UIViewControllerRepresentable {
    let style: SvSheetStyle
    var measuredHeight: CGFloat = 0

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        DispatchQueue.main.async {
            guard let sheet = uiViewController.parent?.sheetPresentationController
                    ?? uiViewController.presentingViewController?.presentedViewController?.sheetPresentationController else {
                return
            }
            switch style {
            case .large:
                sheet.detents = [.large()]
            case .mediumAndLarge:
                sheet.detents = [.medium(), .large()]
            case .compact:
                sheet.detents = [.medium()]
            case .fitContent:
                // iOS 15 only supports .medium() and .large(); pick .large() when content exceeds ~55% screen height.
                let screenHeight = uiViewController.view.window?.windowScene?.screen.bounds.height
                    ?? UIScreen.main.bounds.height
                if measuredHeight > screenHeight * 0.55 {
                    sheet.detents = [.large()]
                } else {
                    sheet.detents = [.medium(), .large()]
                }
            }
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 28
        }
    }
}

@available(iOS 16.0, *)
private struct SvFitContentSheetModifier: ViewModifier {
    let allowExpand: Bool
    @State private var measuredHeight: CGFloat = 0

    private var detents: Set<PresentationDetent> {
        let screenHeight = UIScreen.main.bounds.height
        let maxHeight = screenHeight * 0.88
        let minHeight: CGFloat = 220

        guard measuredHeight > 20 else {
            return allowExpand ? [.medium, .large] : [.medium]
        }
        let targetHeight = max(minHeight, measuredHeight + 16)
        if targetHeight >= maxHeight {
            return [.large]
        }
        return allowExpand ? [.height(targetHeight), .large] : [.height(targetHeight)]
    }

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(SvSheetMeasuredHeightKey.self) { newHeight in
                guard newHeight > 20, abs(newHeight - measuredHeight) > 2 else { return }
                measuredHeight = newHeight
            }
            .presentationDetents(detents)
            .presentationDragIndicator(.visible)
    }
}

private struct SvLegacyFitContentSheetModifier: ViewModifier {
    let allowExpand: Bool
    @State private var measuredHeight: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(SvSheetMeasuredHeightKey.self) { newHeight in
                guard newHeight > 20, abs(newHeight - measuredHeight) > 2 else { return }
                measuredHeight = newHeight
            }
            .background(
                LegacySheetDetentsConfigurator(
                    style: .fitContent(allowExpand: allowExpand),
                    measuredHeight: measuredHeight
                )
            )
    }
}

extension Notification.Name {
    static let svSheetVisibilityChanged = Notification.Name("SuoxiaSheetVisibilityChanged")
    static let svUserActivity = Notification.Name("SuoxiaUserActivity")
}

extension View {
    func svSheetMeasurePart() -> some View {
        self.background(
            GeometryReader { proxy in
                Color.clear.preference(key: SvSheetMeasuredHeightKey.self, value: proxy.size.height)
            }
        )
    }

    func svSheetPresentation(_ style: SvSheetStyle) -> some View {
        self.svSheetPresentationCore(style)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        NotificationCenter.default.post(name: .svUserActivity, object: nil)
                    }
            )
            .onAppear {
                NotificationCenter.default.post(name: .svSheetVisibilityChanged, object: true)
            }
            .onDisappear {
                NotificationCenter.default.post(name: .svSheetVisibilityChanged, object: false)
            }
    }

    @ViewBuilder
    private func svSheetPresentationCore(_ style: SvSheetStyle) -> some View {
        if #available(iOS 16.0, *) {
            switch style {
            case .large:
                self
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            case .mediumAndLarge:
                self
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .compact(let height):
                self
                    .presentationDetents([.height(height)])
                    .presentationDragIndicator(.visible)
            case .fitContent(let allowExpand):
                self.modifier(SvFitContentSheetModifier(allowExpand: allowExpand))
            }
        } else {
            switch style {
            case .fitContent(let allowExpand):
                self.modifier(SvLegacyFitContentSheetModifier(allowExpand: allowExpand))
            default:
                self.background(LegacySheetDetentsConfigurator(style: style))
            }
        }
    }

    @ViewBuilder
    func svClearScrollBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self.onAppear {
                UITextView.appearance().backgroundColor = .clear
                UITableView.appearance().backgroundColor = .clear
            }
        }
    }

    func svToastOverlay(store: VaultStore, topPadding: CGFloat = 10) -> some View {
        self.modifier(SvToastOverlayModifier(store: store, topPadding: topPadding))
    }
}

private struct SvToastOverlayModifier: ViewModifier {
    @ObservedObject var store: VaultStore
    let topPadding: CGFloat

    private var iconName: String {
        switch store.toastLevel {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.circle.fill"
        case .error: return "xmark.circle.fill"
        }
    }

    private var iconColor: Color {
        switch store.toastLevel {
        case .success: return Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        case .warning: return Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
        case .error: return Color(red: 251 / 255, green: 113 / 255, blue: 133 / 255)
        }
    }

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            content

            if let msg = store.toastMsg {
                HStack(spacing: 8) {
                    Image(systemName: iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(iconColor)
                    Text(msg)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 14)
                .padding(.trailing, 16)
                .padding(.vertical, 10)
                .background(Color(red: 17 / 255, green: 24 / 255, blue: 39 / 255).opacity(0.92))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                )
                .shadow(color: Color.black.opacity(0.24), radius: 14, x: 0, y: 6)
                .padding(.horizontal, 24)
                .padding(.top, topPadding)
                .allowsHitTesting(false)
                .zIndex(999)
                .transition(.opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.94)))
            }
        }
    }
}
