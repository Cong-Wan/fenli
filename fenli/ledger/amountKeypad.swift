/*
Author: wilbur
Version: 1.1
Date: 2026-12-22
Description: 提供金额输入框与带加减键、触觉和视觉反馈的自定义数字键盘。
*/
import SwiftUI
import UIKit
import LedgerCore

/// 金额输入框：系统键盘位置替换为自定义数字键盘，加减键位于数字键右侧。
///
/// 进入窗口时自动成为第一响应者并弹出键盘；键盘升降回传焦点状态。
struct AmountField: UIViewRepresentable {
    /// 金额文本（可为加减算式）。
    @Binding var text: String
    /// 表单当前是否把焦点交给金额。
    let isFocused: Bool
    /// 进入窗口时自动聚焦。
    let autoFocus: Bool
    /// 键盘升降时回传焦点状态。
    let onFocusChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> AmountTextField {
        let field = AmountTextField()
        field.delegate = context.coordinator
        field.autoFocus = autoFocus
        field.placeholder = "金额"
        field.accessibilityLabel = "金额"
        field.borderStyle = .none
        field.autocorrectionType = .no
        field.font = UIFontMetrics(forTextStyle: .title2).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 22, weight: .semibold))
        field.adjustsFontSizeToFitWidth = true
        field.minimumFontSize = 14
        field.inputView = context.coordinator.keypad
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.textDidChange(_:)),
                        for: .editingChanged)
        context.coordinator.field = field
        return field
    }

    func updateUIView(_ uiView: AmountTextField, context: Context) {
        context.coordinator.parent = self
        if uiView.text != text {
            uiView.text = text
        }
        if isFocused, !uiView.isFirstResponder, uiView.window != nil {
            uiView.becomeFirstResponder()
        } else if !isFocused, context.coordinator.hadFocus, uiView.isFirstResponder {
            // 只在表单主动收回焦点时退出编辑，文本变化触发的刷新不打断输入。
            uiView.resignFirstResponder()
        }
        context.coordinator.hadFocus = isFocused
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: AmountField
        weak var field: UITextField?
        let keypad = AmountKeypadView()
        /// 上一轮刷新时表单是否把焦点交给金额。
        var hadFocus = false

        init(_ parent: AmountField) {
            self.parent = parent
            super.init()
            keypad.onInsert = { [weak self] token in self?.insert(token) }
            keypad.onDelete = { [weak self] in self?.deleteBackward() }
            keypad.onDone = { [weak self] in self?.field?.resignFirstResponder() }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.onFocusChange(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.onFocusChange(false)
        }

        @objc func textDidChange(_ textField: UITextField) {
            parent.text = textField.text ?? ""
        }

        /// 在光标处插入字符；光标前已是加减运算符时先替换它。
        private func insert(_ token: String) {
            guard let field else { return }
            if let first = token.first, Money.isArithmeticOperator(first),
               let range = field.selectedTextRange, range.isEmpty,
               let previousStart = field.position(from: range.start, offset: -1),
               let previousRange = field.textRange(from: previousStart, to: range.start),
               let previous = field.text(in: previousRange), let last = previous.last,
               Money.isArithmeticOperator(last) {
                field.replace(previousRange, withText: "")
            }
            if let range = field.selectedTextRange {
                field.replace(range, withText: token)
            }
            parent.text = field.text ?? ""
        }

        /// 删除选区或光标前一个字符。
        private func deleteBackward() {
            guard let field, let range = field.selectedTextRange else { return }
            if range.isEmpty {
                guard let start = field.position(from: range.start, offset: -1),
                      let deleteRange = field.textRange(from: start, to: range.start) else { return }
                field.replace(deleteRange, withText: "")
            } else {
                field.replace(range, withText: "")
            }
            parent.text = field.text ?? ""
        }
    }
}

/// 进入窗口时自动成为第一响应者的文本框。
final class AmountTextField: UITextField {
    var autoFocus = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard autoFocus, window != nil else { return }
        autoFocus = false
        // 进入窗口发生在视图更新过程中，延后一拍再聚焦，焦点状态才能写回表单。
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, !self.isFirstResponder else { return }
            self.becomeFirstResponder()
        }
    }
}

/// 金额数字键盘：三列数字键，右侧一列为加、减、删除、完成。
final class AmountKeypadView: UIView {
    /// 键入字符（数字、小数分隔符、加减运算符）。
    var onInsert: ((String) -> Void)?
    /// 退格。
    var onDelete: (() -> Void)?
    /// 收起键盘。
    var onDone: (() -> Void)?

    private enum Key: Hashable {
        case insert(String)
        case delete
        case done
    }

    private static let keyHeight: CGFloat = 52
    private static let spacing: CGFloat = 8
    private static let padding: CGFloat = 8

    /// 每行的键与所占列数（0 键占两列）。
    private var rows: [[(key: Key, span: Int)]] = []
    private var buttons: [Key: UIButton] = [:]
    private lazy var keyFeedback = UIImpactFeedbackGenerator(style: .light, view: self)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGroupedBackground
        autoresizingMask = [.flexibleWidth]
        buildKeys()
        self.frame = CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width,
                           height: Self.contentHeight + Self.bottomSafeInset)
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// 键区高度（不含底部安全区）。
    private static var contentHeight: CGFloat {
        keyHeight * 4 + spacing * 3 + padding * 2
    }

    /// 当前应用窗口的底部安全区（避开 Home 指示条）。
    private static var bottomSafeInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .keyWindow?
            .safeAreaInsets.bottom ?? 0
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let height = Self.contentHeight + Self.bottomSafeInset
        if frame.height != height {
            frame.size.height = height
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let content = bounds.inset(by: UIEdgeInsets(top: Self.padding, left: Self.padding,
                                                    bottom: Self.padding, right: Self.padding))
        let columnWidth = (content.width - Self.spacing * 3) / 4
        let rowHeight = (content.height - Self.spacing * 3) / 4
        for (rowIndex, row) in rows.enumerated() {
            var column = 0
            for (key, span) in row {
                buttons[key]?.frame = CGRect(
                    x: content.minX + CGFloat(column) * (columnWidth + Self.spacing),
                    y: content.minY + CGFloat(rowIndex) * (rowHeight + Self.spacing),
                    width: columnWidth * CGFloat(span) + Self.spacing * CGFloat(span - 1),
                    height: rowHeight)
                column += span
            }
        }
    }

    private func buildKeys() {
        let separator = Locale.current.decimalSeparator ?? "."
        rows = [
            [(.insert("1"), 1), (.insert("2"), 1), (.insert("3"), 1), (.insert("+"), 1)],
            [(.insert("4"), 1), (.insert("5"), 1), (.insert("6"), 1), (.insert("−"), 1)],
            [(.insert("7"), 1), (.insert("8"), 1), (.insert("9"), 1), (.delete, 1)],
            [(.insert(separator), 1), (.insert("0"), 2), (.done, 1)],
        ]
        for row in rows {
            for (key, _) in row {
                let button = makeButton(for: key)
                buttons[key] = button
                addSubview(button)
            }
        }
    }

    private func makeButton(for key: Key) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .fixed
        config.background.cornerRadius = 10
        let title: String
        let fontSize: CGFloat
        var accessibilityLabel: String?
        switch key {
        case .insert(let token):
            title = token
            fontSize = 24
            if token == "+" {
                config.baseBackgroundColor = UIColor(AppTheme.accent)
                config.baseForegroundColor = .white
                accessibilityLabel = "加"
            } else if token == "−" {
                config.baseBackgroundColor = UIColor(AppTheme.accent)
                config.baseForegroundColor = .white
                accessibilityLabel = "减"
            } else {
                config.baseBackgroundColor = .secondarySystemGroupedBackground
                config.baseForegroundColor = .label
            }
        case .delete:
            title = ""
            fontSize = 20
            config.image = UIImage(systemName: "delete.left")
            config.baseBackgroundColor = .tertiarySystemFill
            config.baseForegroundColor = .label
            accessibilityLabel = "删除"
        case .done:
            title = "完成"
            fontSize = 17
            config.baseBackgroundColor = .tertiarySystemFill
            config.baseForegroundColor = .label
            accessibilityLabel = "完成"
        }
        config.title = title
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: fontSize, weight: .regular)
            return outgoing
        }
        let button = UIButton(configuration: config)
        button.accessibilityLabel = accessibilityLabel
        button.configurationUpdateHandler = { [config] button in
            var updatedConfig = config
            if button.isHighlighted {
                updatedConfig.background.backgroundColor = .systemGray3
                updatedConfig.background.backgroundColorTransformer = nil
                updatedConfig.baseForegroundColor = .label
            }
            button.configuration = updatedConfig
        }
        button.addAction(UIAction { [weak self] _ in
            self?.keyFeedback.prepare()
        }, for: .touchDown)
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.keyFeedback.impactOccurred()
            switch key {
            case .insert(let token): self.onInsert?(token)
            case .delete: self.onDelete?()
            case .done: self.onDone?()
            }
        }, for: .primaryActionTriggered)
        return button
    }
}
