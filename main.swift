import AppKit
import Darwin
import Foundation
import LocalAuthentication
import QuartzCore
import Security

// MARK: - Keychain Helper (Never stores password in plaintext files)

enum KeychainHelper {
    private static let service = "com.thejana.sshvpnconnect"

    static func savePassword(_ password: String, account: String) -> OSStatus {
        deletePassword(account: account)
        guard let data = password.data(using: .utf8) else { return errSecParam }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]
        return SecItemAdd(query as CFDictionary, nil)
    }

    static func loadPassword(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func hasPassword(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    @discardableResult
    static func deletePassword(account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Custom Glossy Liquid Input Field (with Animated Focus Glow)

final class GlassInputBox: NSView, NSTextFieldDelegate {
    private var secureField: NSSecureTextField?
    private var plainField: NSTextField?
    private let bgLayer = CAGradientLayer()
    private let sheenLayer = CAGradientLayer()
    private let borderLayer = CALayer()
    private var toggleButton: NSButton?
    private var isSecureMode: Bool
    private var isPasswordRevealed = false
    private var isFocused = false
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    var onTextChanged: (() -> Void)?

    var activeField: NSTextField {
        if isSecureMode && !isPasswordRevealed, let sf = secureField {
            return sf
        }
        return plainField!
    }

    var stringValue: String {
        get { activeField.stringValue }
        set {
            secureField?.stringValue = newValue
            plainField?.stringValue = newValue
        }
    }

    var isEnabled: Bool {
        get { activeField.isEnabled }
        set {
            secureField?.isEnabled = newValue
            plainField?.isEnabled = newValue
            toggleButton?.isEnabled = newValue
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                self.animator().alphaValue = newValue ? 1.0 : 0.52
            }
        }
    }

    private func configureField(_ field: NSTextField, placeholder: String) {
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.textColor = NSColor.white.withAlphaComponent(0.97)
        field.font = NSFont.systemFont(ofSize: 13.5, weight: .medium)
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.delegate = self
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor(calibratedRed: 0.72, green: 0.84, blue: 0.94, alpha: 0.52),
                .font: NSFont.systemFont(ofSize: 13, weight: .regular)
            ]
        )
        field.translatesAutoresizingMaskIntoConstraints = false
    }

    init(placeholder: String, secure: Bool = false) {
        self.isSecureMode = secure
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.masksToBounds = false
        translatesAutoresizingMaskIntoConstraints = false

        bgLayer.cornerRadius = 11
        bgLayer.colors = [
            NSColor(calibratedRed: 0.04, green: 0.08, blue: 0.15, alpha: 0.68).cgColor,
            NSColor(calibratedRed: 0.06, green: 0.11, blue: 0.20, alpha: 0.56).cgColor
        ]
        bgLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        bgLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.insertSublayer(bgLayer, at: 0)

        sheenLayer.cornerRadius = 11
        sheenLayer.colors = [
            NSColor.white.withAlphaComponent(0.14).cgColor,
            NSColor.white.withAlphaComponent(0.02).cgColor,
            NSColor.clear.cgColor
        ]
        sheenLayer.locations = [0.0, 0.35, 1.0]
        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.insertSublayer(sheenLayer, at: 1)

        borderLayer.cornerRadius = 11
        borderLayer.borderWidth = 1.0
        borderLayer.borderColor = NSColor(calibratedRed: 0.55, green: 0.90, blue: 1.0, alpha: 0.24).cgColor
        layer?.insertSublayer(borderLayer, at: 2)

        layer?.shadowColor = NSColor(calibratedRed: 0.0, green: 0.88, blue: 1.0, alpha: 1.0).cgColor
        layer?.shadowOpacity = 0.0
        layer?.shadowRadius = 10
        layer?.shadowOffset = .zero

        let pf = NSTextField()
        configureField(pf, placeholder: placeholder)
        self.plainField = pf
        addSubview(pf)

        let trailingPad: CGFloat = secure ? -42 : -14
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 36),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 245),
            pf.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            pf.trailingAnchor.constraint(equalTo: trailingAnchor, constant: trailingPad),
            pf.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -0.5)
        ])

        if secure {
            let sf = NSSecureTextField()
            configureField(sf, placeholder: placeholder)
            self.secureField = sf
            addSubview(sf)
            pf.isHidden = true

            NSLayoutConstraint.activate([
                sf.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
                sf.trailingAnchor.constraint(equalTo: trailingAnchor, constant: trailingPad),
                sf.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -0.5)
            ])

            let eyeBtn = NSButton(frame: .zero)
            eyeBtn.isBordered = false
            eyeBtn.bezelStyle = .inline
            eyeBtn.target = self
            eyeBtn.action = #selector(togglePasswordVisibility)
            eyeBtn.toolTip = "Show or hide password"
            eyeBtn.wantsLayer = true
            eyeBtn.layer?.cornerRadius = 7
            eyeBtn.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
            eyeBtn.contentTintColor = NSColor(calibratedRed: 0.72, green: 0.92, blue: 1.0, alpha: 0.92)
            if let img = NSImage(systemSymbolName: "eye", accessibilityDescription: "Show password") {
                img.isTemplate = true
                eyeBtn.image = img
                eyeBtn.imageScaling = .scaleProportionallyDown
            } else {
                eyeBtn.title = "Show"
            }
            eyeBtn.translatesAutoresizingMaskIntoConstraints = false
            addSubview(eyeBtn)
            self.toggleButton = eyeBtn

            NSLayoutConstraint.activate([
                eyeBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                eyeBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
                eyeBtn.widthAnchor.constraint(equalToConstant: 28),
                eyeBtn.heightAnchor.constraint(equalToConstant: 24)
            ])

            registerFieldObservers(sf)
        }
        registerFieldObservers(pf)
    }

    private func registerFieldObservers(_ field: NSTextField) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleFocusChange),
            name: NSTextField.textDidBeginEditingNotification,
            object: field
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleFocusChange),
            name: NSTextField.textDidEndEditingNotification,
            object: field
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextChange),
            name: NSTextField.textDidChangeNotification,
            object: field
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layout() {
        super.layout()
        bgLayer.frame = bounds
        sheenLayer.frame = bounds
        borderLayer.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateVisualState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateVisualState()
    }

    override func mouseDown(with event: NSEvent) {
        if activeField.isEnabled {
            window?.makeFirstResponder(activeField)
        }
    }

    @objc private func togglePasswordVisibility() {
        guard isSecureMode, let sf = secureField, let pf = plainField else { return }
        let current = isPasswordRevealed ? pf.stringValue : sf.stringValue
        isPasswordRevealed.toggle()

        if isPasswordRevealed {
            pf.stringValue = current
            sf.isHidden = true
            pf.isHidden = false
            window?.makeFirstResponder(pf)
            if let img = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: "Hide password") {
                img.isTemplate = true
                toggleButton?.image = img
            }
            toggleButton?.contentTintColor = NSColor(calibratedRed: 0.15, green: 0.94, blue: 0.92, alpha: 1.0)
            toggleButton?.layer?.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.78, blue: 0.85, alpha: 0.22).cgColor
        } else {
            sf.stringValue = current
            pf.isHidden = true
            sf.isHidden = false
            window?.makeFirstResponder(sf)
            if let img = NSImage(systemSymbolName: "eye", accessibilityDescription: "Show password") {
                img.isTemplate = true
                toggleButton?.image = img
            }
            toggleButton?.contentTintColor = NSColor(calibratedRed: 0.72, green: 0.92, blue: 1.0, alpha: 0.92)
            toggleButton?.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        }
    }

    @objc private func handleTextChange() {
        onTextChanged?()
    }

    @objc private func handleFocusChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let editorFocused = (self.window?.firstResponder as? NSTextView)?.delegate as? NSTextField === self.activeField
            self.isFocused = editorFocused
            self.updateVisualState()
        }
    }

    private func updateVisualState() {
        guard let root = self.layer else { return }
        let borderColor: CGColor
        let borderWidth: CGFloat
        let shadowOpacity: Float
        let shadowRadius: CGFloat

        if isFocused {
            borderColor = NSColor(calibratedRed: 0.12, green: 0.92, blue: 0.96, alpha: 0.92).cgColor
            borderWidth = 1.4
            shadowOpacity = 0.55
            shadowRadius = 11
        } else if isHovered {
            borderColor = NSColor(calibratedRed: 0.45, green: 0.88, blue: 1.0, alpha: 0.52).cgColor
            borderWidth = 1.1
            shadowOpacity = 0.22
            shadowRadius = 7
        } else {
            borderColor = NSColor(calibratedRed: 0.55, green: 0.90, blue: 1.0, alpha: 0.24).cgColor
            borderWidth = 1.0
            shadowOpacity = 0.0
            shadowRadius = 4
        }

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        borderLayer.borderColor = borderColor
        borderLayer.borderWidth = borderWidth
        root.shadowOpacity = shadowOpacity
        root.shadowRadius = shadowRadius
        CATransaction.commit()
    }

    func refreshFocusState() {
        let editorFocused = (window?.firstResponder as? NSTextView)?.delegate as? NSTextField === activeField
        if editorFocused != isFocused {
            isFocused = editorFocused
            updateVisualState()
        }
    }
}

// MARK: - Glowing Save Password Pill Toggle

final class GlassTogglePill: NSView {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let bgLayer = CAGradientLayer()
    private let borderLayer = CALayer()
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    var isOn: Bool = false {
        didSet { updateState(animated: true) }
    }

    var isEnabled: Bool = true {
        didSet {
            alphaValue = isEnabled ? 1.0 : 0.46
        }
    }

    init(title: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.masksToBounds = false
        translatesAutoresizingMaskIntoConstraints = false

        bgLayer.cornerRadius = 9
        bgLayer.startPoint = CGPoint(x: 0, y: 0.5)
        bgLayer.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.insertSublayer(bgLayer, at: 0)

        borderLayer.cornerRadius = 9
        borderLayer.borderWidth = 1.0
        layer?.insertSublayer(borderLayer, at: 1)

        layer?.shadowOffset = .zero
        layer?.shadowRadius = 8

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        label.stringValue = title
        label.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.heightAnchor.constraint(equalToConstant: 14),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -0.5)
        ])

        updateState(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        bgLayer.frame = bounds
        borderLayer.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateState(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateState(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isOn.toggle()
    }

    private func updateState(animated: Bool) {
        let duration: CFTimeInterval = animated ? 0.18 : 0.0
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)

        if isOn {
            bgLayer.colors = [
                NSColor(calibratedRed: 0.00, green: 0.72, blue: 0.80, alpha: 0.34).cgColor,
                NSColor(calibratedRed: 0.06, green: 0.82, blue: 0.58, alpha: 0.28).cgColor
            ]
            borderLayer.borderColor = NSColor(calibratedRed: 0.20, green: 0.96, blue: 0.85, alpha: 0.82).cgColor
            layer?.shadowColor = NSColor(calibratedRed: 0.05, green: 0.90, blue: 0.80, alpha: 1.0).cgColor
            layer?.shadowOpacity = isHovered ? 0.55 : 0.34
            if let img = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Saved") {
                img.isTemplate = true
                iconView.image = img
            }
            iconView.contentTintColor = NSColor(calibratedRed: 0.25, green: 1.0, blue: 0.82, alpha: 1.0)
            label.textColor = .white
        } else {
            bgLayer.colors = [
                NSColor(calibratedRed: 0.14, green: 0.22, blue: 0.34, alpha: isHovered ? 0.78 : 0.62).cgColor,
                NSColor(calibratedRed: 0.09, green: 0.15, blue: 0.25, alpha: isHovered ? 0.78 : 0.62).cgColor
            ]
            borderLayer.borderColor = NSColor(calibratedRed: 0.60, green: 0.88, blue: 1.0, alpha: isHovered ? 0.65 : 0.40).cgColor
            layer?.shadowColor = NSColor(calibratedRed: 0.0, green: 0.85, blue: 0.96, alpha: 1.0).cgColor
            layer?.shadowOpacity = isHovered ? 0.25 : 0.0
            if let img = NSImage(systemSymbolName: "circle", accessibilityDescription: "Not saved") {
                img.isTemplate = true
                iconView.image = img
            }
            iconView.contentTintColor = NSColor(calibratedRed: 0.78, green: 0.90, blue: 1.0, alpha: 0.88)
            label.textColor = NSColor.white.withAlphaComponent(0.92)
        }
        CATransaction.commit()
    }
}

// MARK: - Custom Glossy Glowing Pill Button

final class GlowButton: NSButton {
    enum Style {
        case primary   // Cyan -> Emerald liquid gradient + glow
        case danger    // Vibrant Red gradient + glow
        case secondary // Frosted glass pill + cyan rim
        case compact   // Smaller frosted glass pill for Touch ID button
    }

    private let style: Style
    private let gradientLayer = CAGradientLayer()
    private let sheenLayer = CAGradientLayer()
    private let borderLayer = CALayer()
    private var trackingArea: NSTrackingArea?
    private var isHovered = false
    private var isPulsing = false

    init(title: String, style: Style, target: AnyObject?, action: Selector?) {
        self.style = style
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        self.isBordered = false
        self.wantsLayer = true
        self.focusRingType = .none
        setupLayers()
        applyTitle(title)
        updateAppearance(animated: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        guard let root = self.layer else { return }
        let radius: CGFloat = (style == .compact) ? 8 : 11
        root.cornerRadius = radius
        root.masksToBounds = false

        gradientLayer.cornerRadius = radius
        gradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
        gradientLayer.endPoint = CGPoint(x: 1, y: 0.5)

        sheenLayer.cornerRadius = radius
        sheenLayer.colors = [
            NSColor.white.withAlphaComponent(0.28).cgColor,
            NSColor.white.withAlphaComponent(0.03).cgColor,
            NSColor.clear.cgColor
        ]
        sheenLayer.locations = [0.0, 0.45, 1.0]
        sheenLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 0.0)

        borderLayer.cornerRadius = radius
        borderLayer.borderWidth = 1.0

        switch style {
        case .primary:
            gradientLayer.colors = [
                NSColor(calibratedRed: 0.00, green: 0.80, blue: 0.88, alpha: 0.96).cgColor,
                NSColor(calibratedRed: 0.06, green: 0.86, blue: 0.60, alpha: 0.96).cgColor
            ]
            borderLayer.borderColor = NSColor(calibratedRed: 0.65, green: 1.0, blue: 0.95, alpha: 0.60).cgColor
            root.shadowColor = NSColor(calibratedRed: 0.0, green: 0.92, blue: 0.78, alpha: 1.0).cgColor
            root.shadowOpacity = 0.50
            root.shadowRadius = 14
            root.shadowOffset = .zero
        case .danger:
            gradientLayer.colors = [
                NSColor(calibratedRed: 0.98, green: 0.23, blue: 0.29, alpha: 0.96).cgColor,
                NSColor(calibratedRed: 0.78, green: 0.08, blue: 0.17, alpha: 0.96).cgColor
            ]
            borderLayer.borderColor = NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.65, alpha: 0.58).cgColor
            root.shadowColor = NSColor(calibratedRed: 1.0, green: 0.18, blue: 0.26, alpha: 1.0).cgColor
            root.shadowOpacity = 0.55
            root.shadowRadius = 14
            root.shadowOffset = .zero
        case .secondary, .compact:
            gradientLayer.colors = [
                NSColor(calibratedRed: 0.14, green: 0.22, blue: 0.34, alpha: 0.62).cgColor,
                NSColor(calibratedRed: 0.09, green: 0.15, blue: 0.25, alpha: 0.62).cgColor
            ]
            borderLayer.borderColor = NSColor(calibratedRed: 0.45, green: 0.90, blue: 1.0, alpha: 0.38).cgColor
            root.shadowColor = NSColor(calibratedRed: 0.0, green: 0.86, blue: 0.96, alpha: 1.0).cgColor
            root.shadowOpacity = 0.14
            root.shadowRadius = 7
            root.shadowOffset = .zero
        }

        root.insertSublayer(gradientLayer, at: 0)
        root.insertSublayer(sheenLayer, at: 1)
        root.insertSublayer(borderLayer, at: 2)
    }

    private func applyTitle(_ text: String) {
        let color: NSColor = (style == .primary)
            ? NSColor(calibratedRed: 0.02, green: 0.09, blue: 0.14, alpha: 1.0)
            : NSColor.white.withAlphaComponent(0.96)
        let fontSize: CGFloat = (style == .compact) ? 11.5 : 13.5
        let attr = NSMutableAttributedString(string: text)
        attr.addAttributes([
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        ], range: NSRange(location: 0, length: text.count))
        self.attributedTitle = attr
    }

    override var title: String {
        didSet {
            applyTitle(title)
        }
    }

    override func layout() {
        super.layout()
        gradientLayer.frame = bounds
        sheenLayer.frame = bounds
        borderLayer.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance(animated: true)
    }

    override var isEnabled: Bool {
        didSet {
            updateAppearance(animated: true)
        }
    }

    func setPulsing(_ active: Bool) {
        guard active != isPulsing, let root = self.layer else { return }
        isPulsing = active
        if active {
            let rAnim = CABasicAnimation(keyPath: "shadowRadius")
            rAnim.fromValue = 9
            rAnim.toValue = 22
            rAnim.duration = 0.80
            rAnim.autoreverses = true
            rAnim.repeatCount = .infinity
            rAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            root.add(rAnim, forKey: "glowPulse")

            let opAnim = CABasicAnimation(keyPath: "shadowOpacity")
            opAnim.fromValue = 0.40
            opAnim.toValue = 0.90
            opAnim.duration = 0.80
            opAnim.autoreverses = true
            opAnim.repeatCount = .infinity
            opAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            root.add(opAnim, forKey: "opacityPulse")
        } else {
            root.removeAnimation(forKey: "glowPulse")
            root.removeAnimation(forKey: "opacityPulse")
            updateAppearance(animated: true)
        }
    }

    private func updateAppearance(animated: Bool) {
        guard let root = self.layer else { return }
        let baseOpacity: Float
        let baseRadius: CGFloat
        switch style {
        case .primary:
            baseOpacity = isHovered ? 0.85 : 0.48
            baseRadius = isHovered ? 18 : 13
        case .danger:
            baseOpacity = isHovered ? 0.88 : 0.54
            baseRadius = isHovered ? 18 : 13
        case .secondary, .compact:
            baseOpacity = isHovered ? 0.46 : 0.14
            baseRadius = isHovered ? 12 : 6
        }

        let targetAlpha: CGFloat = isEnabled ? (isHovered ? 1.0 : 0.94) : 0.46
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().alphaValue = targetAlpha
            }
            let rAnim = CABasicAnimation(keyPath: "shadowRadius")
            rAnim.toValue = baseRadius
            rAnim.duration = 0.18
            root.add(rAnim, forKey: "hoverRadius")

            let oAnim = CABasicAnimation(keyPath: "shadowOpacity")
            oAnim.toValue = baseOpacity
            oAnim.duration = 0.18
            root.add(oAnim, forKey: "hoverOpacity")
        } else {
            self.alphaValue = targetAlpha
        }
        root.shadowRadius = baseRadius
        root.shadowOpacity = baseOpacity
    }

    override var intrinsicContentSize: NSSize {
        if style == .compact {
            return NSSize(width: super.intrinsicContentSize.width + 18, height: 24)
        }
        return NSSize(width: super.intrinsicContentSize.width + 30, height: 36)
    }
}

// MARK: - Animated Pulse Status Dot

final class PulseDotView: NSView {
    private let coreLayer = CALayer()
    private let ringLayer = CALayer()
    private var dotColor: NSColor = .systemGray

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        ringLayer.cornerRadius = frameRect.width / 2
        ringLayer.opacity = 0.0
        layer?.addSublayer(ringLayer)

        let inset: CGFloat = 5
        let coreSize = max(6, frameRect.width - inset * 2)
        coreLayer.frame = NSRect(x: inset, y: inset, width: coreSize, height: coreSize)
        coreLayer.cornerRadius = coreSize / 2
        coreLayer.shadowOffset = .zero
        coreLayer.shadowRadius = 7
        coreLayer.shadowOpacity = 0.0
        layer?.addSublayer(coreLayer)

        setColor(dotColor, pulsing: false, glowing: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        ringLayer.frame = bounds
        ringLayer.cornerRadius = bounds.width / 2
        let inset: CGFloat = 5
        let coreSize = max(6, bounds.width - inset * 2)
        coreLayer.frame = NSRect(x: inset, y: inset, width: coreSize, height: coreSize)
        coreLayer.cornerRadius = coreSize / 2
    }

    func setColor(_ color: NSColor, pulsing: Bool, glowing: Bool = true) {
        dotColor = color
        coreLayer.backgroundColor = color.cgColor
        coreLayer.shadowColor = color.cgColor
        coreLayer.shadowOpacity = glowing ? 0.95 : 0.0
        ringLayer.backgroundColor = color.withAlphaComponent(0.55).cgColor

        ringLayer.removeAllAnimations()
        if pulsing {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.45
            scale.toValue = 1.65

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.80
            fade.toValue = 0.0

            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 1.55
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ringLayer.add(group, forKey: "radarPulse")
        } else {
            ringLayer.opacity = 0.0
        }
    }
}

// MARK: - Glossy Transparent Liquid Glass Background

final class LiquidGlassBackgroundView: NSVisualEffectView {
    private let tintLayer = CAGradientLayer()
    private let cyanOrb = CAGradientLayer()
    private let emeraldOrb = CAGradientLayer()
    private let indigoOrb = CAGradientLayer()
    private let glossySheen = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.masksToBounds = true

        tintLayer.colors = [
            NSColor(calibratedRed: 0.03, green: 0.07, blue: 0.14, alpha: 0.62).cgColor,
            NSColor(calibratedRed: 0.04, green: 0.10, blue: 0.18, alpha: 0.56).cgColor,
            NSColor(calibratedRed: 0.03, green: 0.12, blue: 0.16, alpha: 0.62).cgColor
        ]
        tintLayer.startPoint = CGPoint(x: 0, y: 1)
        tintLayer.endPoint = CGPoint(x: 1, y: 0)
        layer?.addSublayer(tintLayer)

        cyanOrb.type = .radial
        cyanOrb.colors = [
            NSColor(calibratedRed: 0.00, green: 0.85, blue: 0.96, alpha: 0.30).cgColor,
            NSColor(calibratedRed: 0.00, green: 0.85, blue: 0.96, alpha: 0.0).cgColor
        ]
        cyanOrb.startPoint = CGPoint(x: 0.5, y: 0.5)
        cyanOrb.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer?.addSublayer(cyanOrb)

        emeraldOrb.type = .radial
        emeraldOrb.colors = [
            NSColor(calibratedRed: 0.05, green: 0.90, blue: 0.62, alpha: 0.24).cgColor,
            NSColor(calibratedRed: 0.05, green: 0.90, blue: 0.62, alpha: 0.0).cgColor
        ]
        emeraldOrb.startPoint = CGPoint(x: 0.5, y: 0.5)
        emeraldOrb.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer?.addSublayer(emeraldOrb)

        indigoOrb.type = .radial
        indigoOrb.colors = [
            NSColor(calibratedRed: 0.22, green: 0.45, blue: 0.98, alpha: 0.20).cgColor,
            NSColor(calibratedRed: 0.22, green: 0.45, blue: 0.98, alpha: 0.0).cgColor
        ]
        indigoOrb.startPoint = CGPoint(x: 0.5, y: 0.5)
        indigoOrb.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer?.addSublayer(indigoOrb)

        glossySheen.colors = [
            NSColor.white.withAlphaComponent(0.11).cgColor,
            NSColor.white.withAlphaComponent(0.02).cgColor,
            NSColor.clear.cgColor
        ]
        glossySheen.locations = [0.0, 0.42, 1.0]
        glossySheen.startPoint = CGPoint(x: 0.0, y: 1.0)
        glossySheen.endPoint = CGPoint(x: 0.75, y: 0.25)
        layer?.addSublayer(glossySheen)

        startLiquidAnimations()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        tintLayer.frame = bounds
        glossySheen.frame = bounds
        cyanOrb.frame = NSRect(x: bounds.width - 240, y: bounds.height - 230, width: 340, height: 340)
        emeraldOrb.frame = NSRect(x: -120, y: -110, width: 320, height: 320)
        indigoOrb.frame = NSRect(x: bounds.width * 0.25, y: bounds.height * 0.35, width: 300, height: 300)
    }

    private func startLiquidAnimations() {
        let cyanDrift = CABasicAnimation(keyPath: "transform.translation")
        cyanDrift.fromValue = NSValue(size: NSSize(width: -18, height: 10))
        cyanDrift.toValue = NSValue(size: NSSize(width: 24, height: -26))
        cyanDrift.duration = 6.5
        cyanDrift.autoreverses = true
        cyanDrift.repeatCount = .infinity
        cyanDrift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cyanOrb.add(cyanDrift, forKey: "cyanDrift")

        let cyanPulse = CABasicAnimation(keyPath: "opacity")
        cyanPulse.fromValue = 0.65
        cyanPulse.toValue = 1.0
        cyanPulse.duration = 4.4
        cyanPulse.autoreverses = true
        cyanPulse.repeatCount = .infinity
        cyanPulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        cyanOrb.add(cyanPulse, forKey: "cyanBreath")

        let emDrift = CABasicAnimation(keyPath: "transform.translation")
        emDrift.fromValue = NSValue(size: NSSize(width: 14, height: -12))
        emDrift.toValue = NSValue(size: NSSize(width: -20, height: 28))
        emDrift.duration = 7.4
        emDrift.autoreverses = true
        emDrift.repeatCount = .infinity
        emDrift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        emeraldOrb.add(emDrift, forKey: "emeraldDrift")

        let emPulse = CABasicAnimation(keyPath: "opacity")
        emPulse.fromValue = 1.0
        emPulse.toValue = 0.50
        emPulse.duration = 5.2
        emPulse.autoreverses = true
        emPulse.repeatCount = .infinity
        emPulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        emeraldOrb.add(emPulse, forKey: "emeraldBreath")

        let indPulse = CABasicAnimation(keyPath: "opacity")
        indPulse.fromValue = 0.40
        indPulse.toValue = 0.90
        indPulse.duration = 6.0
        indPulse.autoreverses = true
        indPulse.repeatCount = .infinity
        indPulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        indigoOrb.add(indPulse, forKey: "indigoBreath")
    }
}

// MARK: - Glossy Frosted Glass Card

final class GlassCardView: NSView {
    private let sheenLayer = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.11, blue: 0.19, alpha: 0.46).cgColor
        layer?.cornerRadius = 18
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor(calibratedRed: 0.60, green: 0.92, blue: 1.0, alpha: 0.28).cgColor
        layer?.shadowColor = NSColor(calibratedRed: 0.0, green: 0.85, blue: 0.96, alpha: 1.0).cgColor
        layer?.shadowOpacity = 0.14
        layer?.shadowRadius = 22
        layer?.shadowOffset = .zero

        sheenLayer.cornerRadius = 18
        sheenLayer.colors = [
            NSColor.white.withAlphaComponent(0.11).cgColor,
            NSColor.white.withAlphaComponent(0.02).cgColor,
            NSColor.clear.cgColor
        ]
        sheenLayer.locations = [0.0, 0.30, 1.0]
        sheenLayer.startPoint = CGPoint(x: 0.2, y: 1.0)
        sheenLayer.endPoint = CGPoint(x: 0.8, y: 0.0)
        layer?.insertSublayer(sheenLayer, at: 0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        sheenLayer.frame = bounds
    }

    func setAccentColor(_ color: NSColor) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.35)
        layer?.borderColor = color.withAlphaComponent(0.42).cgColor
        layer?.shadowColor = color.cgColor
        layer?.shadowOpacity = 0.26
        CATransaction.commit()
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let confFile = NSHomeDirectory() + "/.ssh_vpn_last"
    private let pidFile = "/tmp/ssh_vpn_tunnel.pid"
    private let svcFile = "/tmp/ssh_vpn_service.txt"
    private let metaFile = "/tmp/ssh_vpn_meta.txt"
    private let errFile = "/tmp/ssh_vpn_err.log"

    private var window: NSWindow!
    private var bgView: LiquidGlassBackgroundView!

    // Form controls
    private var formContainer: NSView!
    private var formCard: GlassCardView!
    private var formDot: PulseDotView!
    private var formStateBadge: NSTextField!
    private var hostField: GlassInputBox!
    private var portField: GlassInputBox!
    private var userField: GlassInputBox!
    private var passField: GlassInputBox!
    private var socksField: GlassInputBox!
    private var sniField: GlassInputBox!
    private var savePasswordCheck: GlassTogglePill!
    private var useSavedButton: GlowButton!
    private var allInputBoxes: [GlassInputBox] = []
    private var connectButton: GlowButton!
    private var formSpinner: NSProgressIndicator!
    private var formStatusLabel: NSTextField!

    // Status controls
    private var statusContainer: NSView!
    private var statusCard: GlassCardView!
    private var statusDot: PulseDotView!
    private var statusTitleLabel: NSTextField!
    private var serverValueLabel: NSTextField!
    private var sniValueLabel: NSTextField!
    private var networkValueLabel: NSTextField!
    private var ipValueLabel: NSTextField!
    private var statusSpinner: NSProgressIndicator!
    private var checkIPButton: GlowButton!
    private var disconnectButton: GlowButton!

    private var currentService: String = "Wi-Fi"
    private var currentSocksPort: String = "1080"
    private var currentServerLabel: String = ""
    private var currentSNI: String = ""
    private var firstResponderObserver: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenus()
        setupWindow()
        loadLastConfig()
        refreshSavedPasswordButton()

        firstResponderObserver = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.allInputBoxes.forEach { $0.refreshFocusState() }
            }
        }

        if isTunnelRunning() {
            loadRunningMeta()
            showStatusView(ip: "Checking...", animated: false)
            refreshPublicIP()
        } else {
            setFormIndicatorState(.disconnected)
            showFormView(animated: false)
        }

        window.alphaValue = 0.0
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1.0
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // MARK: - Form Status Indicator States

    private enum FormIndicatorState {
        case disconnected
        case connecting
        case error
    }

    private func setFormIndicatorState(_ state: FormIndicatorState) {
        switch state {
        case .disconnected:
            formDot.setColor(NSColor(calibratedWhite: 0.56, alpha: 0.90), pulsing: false, glowing: false)
            formStateBadge.stringValue = "Not connected"
            formStateBadge.textColor = NSColor(calibratedWhite: 0.72, alpha: 0.85)
            formCard.setAccentColor(NSColor(calibratedRed: 0.35, green: 0.75, blue: 0.90, alpha: 0.85))
        case .connecting:
            formDot.setColor(NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.20, alpha: 1.0), pulsing: true, glowing: true)
            formStateBadge.stringValue = "Connecting..."
            formStateBadge.textColor = NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.36, alpha: 1.0)
            formCard.setAccentColor(NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.20, alpha: 1.0))
        case .error:
            formDot.setColor(NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.34, alpha: 1.0), pulsing: false, glowing: true)
            formStateBadge.stringValue = "Connection failed"
            formStateBadge.textColor = NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.50, alpha: 1.0)
            formCard.setAccentColor(NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.34, alpha: 1.0))
        }
    }

    // MARK: - Menus

    private func setupMenus() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit SSH VPN Connect", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    // MARK: - Window & UI

    private func setupWindow() {
        let rect = NSRect(x: 0, y: 0, width: 472, height: 508)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "SSH VPN Connect"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self

        bgView = LiquidGlassBackgroundView(frame: rect)
        window.contentView = bgView

        buildFormView()
        buildStatusView()
    }

    private func makeLabel(_ text: String, bold: Bool = false, size: CGFloat = 13, color: NSColor = .white) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = bold ? NSFont.systemFont(ofSize: size, weight: .bold) : NSFont.systemFont(ofSize: size, weight: .medium)
        label.textColor = color
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }

    private func makeRow(title: String, box: GlassInputBox) -> NSStackView {
        let label = makeLabel(title, size: 12.5, color: NSColor(calibratedWhite: 0.92, alpha: 0.90))
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 112).isActive = true

        let row = NSStackView(views: [label, box])
        row.orientation = .horizontal
        row.spacing = 12
        row.alignment = .centerY
        return row
    }

    private func buildFormView() {
        formContainer = NSView()
        formContainer.wantsLayer = true
        formContainer.translatesAutoresizingMaskIntoConstraints = false
        bgView.addSubview(formContainer)

        NSLayoutConstraint.activate([
            formContainer.topAnchor.constraint(equalTo: bgView.topAnchor),
            formContainer.leadingAnchor.constraint(equalTo: bgView.leadingAnchor),
            formContainer.trailingAnchor.constraint(equalTo: bgView.trailingAnchor),
            formContainer.bottomAnchor.constraint(equalTo: bgView.bottomAnchor)
        ])

        formDot = PulseDotView(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        formDot.translatesAutoresizingMaskIntoConstraints = false
        formDot.widthAnchor.constraint(equalToConstant: 18).isActive = true
        formDot.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let header = makeLabel("SSH VPN Connect", bold: true, size: 18.5, color: .white)
        formStateBadge = makeLabel("Not connected", size: 11.5, color: NSColor(calibratedWhite: 0.72, alpha: 0.85))
        let titleRow = NSStackView(views: [formDot, header, formStateBadge])
        titleRow.orientation = .horizontal
        titleRow.spacing = 9
        titleRow.alignment = .centerY

        let subheader = makeLabel(
            "Leave password blank for SSH key. Add SNI only for SSH-over-TLS ports.",
            size: 11.5,
            color: NSColor(calibratedRed: 0.80, green: 0.89, blue: 0.96, alpha: 0.82)
        )

        formCard = GlassCardView()
        formCard.translatesAutoresizingMaskIntoConstraints = false

        hostField = GlassInputBox(placeholder: "VPS IP or Hostname")
        portField = GlassInputBox(placeholder: "22 (or TLS port like 443)")
        userField = GlassInputBox(placeholder: "root")
        passField = GlassInputBox(placeholder: "Optional (blank = SSH key)", secure: true)
        socksField = GlassInputBox(placeholder: "1080")
        sniField = GlassInputBox(placeholder: "Optional TLS SNI (e.g. host.example.com)")
        allInputBoxes = [hostField, portField, userField, passField, socksField, sniField]

        hostField.onTextChanged = { [weak self] in self?.refreshSavedPasswordButton() }
        portField.onTextChanged = { [weak self] in self?.refreshSavedPasswordButton() }
        userField.onTextChanged = { [weak self] in self?.refreshSavedPasswordButton() }

        // Save password checkbox + Touch ID unlock button
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.widthAnchor.constraint(equalToConstant: 112).isActive = true

        savePasswordCheck = GlassTogglePill(title: "Save password")

        useSavedButton = GlowButton(title: "Unlock Saved", style: .compact, target: self, action: #selector(handleUnlockSavedPassword))
        if let touchImg = NSImage(systemSymbolName: "touchid", accessibilityDescription: "Touch ID") {
            touchImg.isTemplate = true
            useSavedButton.image = touchImg
            useSavedButton.imagePosition = .imageLeading
            useSavedButton.imageHugsTitle = true
            useSavedButton.contentTintColor = NSColor(calibratedRed: 0.45, green: 0.96, blue: 1.0, alpha: 1.0)
        }
        useSavedButton.isHidden = true

        let keyRow = NSStackView(views: [spacer, savePasswordCheck, useSavedButton])
        keyRow.orientation = .horizontal
        keyRow.spacing = 12
        keyRow.alignment = .centerY

        let fieldsStack = NSStackView(views: [
            makeRow(title: "Server Host / IP", box: hostField),
            makeRow(title: "SSH / TLS Port", box: portField),
            makeRow(title: "Username", box: userField),
            makeRow(title: "Password", box: passField),
            keyRow,
            makeRow(title: "SOCKS5 Port", box: socksField),
            makeRow(title: "SNI (Optional)", box: sniField)
        ])
        fieldsStack.orientation = .vertical
        fieldsStack.alignment = .leading
        fieldsStack.spacing = 11
        fieldsStack.edgeInsets = NSEdgeInsets(top: 19, left: 18, bottom: 19, right: 20)
        fieldsStack.translatesAutoresizingMaskIntoConstraints = false
        formCard.addSubview(fieldsStack)
        NSLayoutConstraint.activate([
            fieldsStack.topAnchor.constraint(equalTo: formCard.topAnchor),
            fieldsStack.leadingAnchor.constraint(equalTo: formCard.leadingAnchor),
            fieldsStack.trailingAnchor.constraint(equalTo: formCard.trailingAnchor),
            fieldsStack.bottomAnchor.constraint(equalTo: formCard.bottomAnchor)
        ])

        formStatusLabel = makeLabel("", size: 11.5, color: NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.50, alpha: 1.0))
        formStatusLabel.maximumNumberOfLines = 3
        formStatusLabel.lineBreakMode = .byWordWrapping
        formStatusLabel.preferredMaxLayoutWidth = 412
        formStatusLabel.isHidden = true

        formSpinner = NSProgressIndicator()
        formSpinner.style = .spinning
        formSpinner.controlSize = .small
        formSpinner.isDisplayedWhenStopped = false

        connectButton = GlowButton(title: "Connect", style: .primary, target: self, action: #selector(handleConnect))
        connectButton.keyEquivalent = "\r"

        let buttonRow = NSStackView(views: [formSpinner, connectButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 12
        buttonRow.alignment = .centerY

        let outer = NSStackView(views: [
            titleRow,
            subheader,
            formCard,
            formStatusLabel,
            buttonRow
        ])
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 12
        outer.edgeInsets = NSEdgeInsets(top: 38, left: 26, bottom: 24, right: 26)
        outer.translatesAutoresizingMaskIntoConstraints = false

        formContainer.addSubview(outer)
        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: formContainer.topAnchor),
            outer.leadingAnchor.constraint(equalTo: formContainer.leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: formContainer.trailingAnchor),
            outer.bottomAnchor.constraint(equalTo: formContainer.bottomAnchor),
            formCard.widthAnchor.constraint(equalTo: outer.widthAnchor, constant: -52),
            buttonRow.trailingAnchor.constraint(equalTo: outer.trailingAnchor, constant: -26)
        ])
    }

    private func buildStatusView() {
        statusContainer = NSView()
        statusContainer.wantsLayer = true
        statusContainer.translatesAutoresizingMaskIntoConstraints = false
        statusContainer.isHidden = true
        bgView.addSubview(statusContainer)

        NSLayoutConstraint.activate([
            statusContainer.topAnchor.constraint(equalTo: bgView.topAnchor),
            statusContainer.leadingAnchor.constraint(equalTo: bgView.leadingAnchor),
            statusContainer.trailingAnchor.constraint(equalTo: bgView.trailingAnchor),
            statusContainer.bottomAnchor.constraint(equalTo: bgView.bottomAnchor)
        ])

        statusDot = PulseDotView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        statusDot.setColor(NSColor(calibratedRed: 0.10, green: 0.94, blue: 0.58, alpha: 1.0), pulsing: true, glowing: true)
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 20).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 20).isActive = true

        statusTitleLabel = makeLabel("SSH VPN CONNECTED", bold: true, size: 18, color: .white)
        let titleRow = NSStackView(views: [statusDot, statusTitleLabel])
        titleRow.orientation = .horizontal
        titleRow.spacing = 10
        titleRow.alignment = .centerY

        statusCard = GlassCardView()
        statusCard.setAccentColor(NSColor(calibratedRed: 0.10, green: 0.94, blue: 0.58, alpha: 1.0))
        statusCard.translatesAutoresizingMaskIntoConstraints = false

        serverValueLabel = makeLabel("—", bold: true, size: 13.5, color: .white)
        sniValueLabel = makeLabel("None (Direct SSH)", size: 13, color: NSColor(calibratedRed: 0.52, green: 0.95, blue: 1.0, alpha: 1.0))
        networkValueLabel = makeLabel("—", size: 13, color: NSColor(calibratedWhite: 0.93, alpha: 0.95))
        ipValueLabel = makeLabel("Checking...", bold: true, size: 13.5, color: NSColor(calibratedRed: 0.22, green: 0.98, blue: 0.68, alpha: 1.0))

        let muted = NSColor(calibratedRed: 0.78, green: 0.87, blue: 0.95, alpha: 0.82)
        let infoGrid = NSGridView(views: [
            [makeLabel("Server:", size: 12.5, color: muted), serverValueLabel],
            [makeLabel("TLS SNI:", size: 12.5, color: muted), sniValueLabel],
            [makeLabel("Network:", size: 12.5, color: muted), networkValueLabel],
            [makeLabel("Public IP:", size: 12.5, color: muted), ipValueLabel]
        ])
        infoGrid.rowSpacing = 12
        infoGrid.columnSpacing = 16
        infoGrid.column(at: 0).xPlacement = .trailing
        infoGrid.column(at: 1).xPlacement = .leading
        infoGrid.translatesAutoresizingMaskIntoConstraints = false

        statusCard.addSubview(infoGrid)
        NSLayoutConstraint.activate([
            infoGrid.topAnchor.constraint(equalTo: statusCard.topAnchor, constant: 20),
            infoGrid.leadingAnchor.constraint(equalTo: statusCard.leadingAnchor, constant: 22),
            infoGrid.trailingAnchor.constraint(equalTo: statusCard.trailingAnchor, constant: -22),
            infoGrid.bottomAnchor.constraint(equalTo: statusCard.bottomAnchor, constant: -20)
        ])

        statusSpinner = NSProgressIndicator()
        statusSpinner.style = .spinning
        statusSpinner.controlSize = .small
        statusSpinner.isDisplayedWhenStopped = false

        checkIPButton = GlowButton(title: "Check IP", style: .secondary, target: self, action: #selector(handleCheckIP))
        disconnectButton = GlowButton(title: "Disconnect", style: .danger, target: self, action: #selector(handleDisconnect))

        let buttonRow = NSStackView(views: [statusSpinner, checkIPButton, disconnectButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 12
        buttonRow.alignment = .centerY

        let outer = NSStackView(views: [
            titleRow,
            statusCard,
            buttonRow
        ])
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 18
        outer.edgeInsets = NSEdgeInsets(top: 40, left: 26, bottom: 26, right: 26)
        outer.translatesAutoresizingMaskIntoConstraints = false

        statusContainer.addSubview(outer)
        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: statusContainer.topAnchor),
            outer.leadingAnchor.constraint(equalTo: statusContainer.leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: statusContainer.trailingAnchor),
            outer.bottomAnchor.constraint(equalTo: statusContainer.bottomAnchor),
            statusCard.widthAnchor.constraint(equalTo: outer.widthAnchor, constant: -52),
            buttonRow.trailingAnchor.constraint(equalTo: outer.trailingAnchor, constant: -26)
        ])
    }

    // MARK: - Keychain + Biometrics

    private func currentAccountKey() -> String? {
        let host = hostField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var port = portField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = userField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if port.isEmpty { port = "22" }
        guard !host.isEmpty, !user.isEmpty else { return nil }
        return "\(user)@\(host):\(port)"
    }

    private func refreshSavedPasswordButton() {
        if let account = currentAccountKey(), KeychainHelper.hasPassword(account: account) {
            useSavedButton.isHidden = false
            savePasswordCheck.isOn = true
        } else {
            useSavedButton.isHidden = true
        }
    }

    @objc private func handleUnlockSavedPassword() {
        guard let account = currentAccountKey() else {
            showFormError("Enter Server Host and Username first.")
            return
        }

        let context = LAContext()
        context.localizedFallbackTitle = "Use Mac Password"
        var authError: NSError?
        let reason = "Unlock your saved SSH password for \(account)"

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            showFormError(authError?.localizedDescription ?? "Biometrics/password authentication is unavailable.")
            return
        }

        useSavedButton.isEnabled = false
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.useSavedButton.isEnabled = true
                if success {
                    if let saved = KeychainHelper.loadPassword(account: account) {
                        self.passField.stringValue = saved
                        self.formStatusLabel.isHidden = true
                        self.setFormIndicatorState(.disconnected)
                    } else {
                        self.showFormError("No saved password found for \(account).")
                    }
                } else if let laErr = error as? LAError, laErr.code != .userCancel && laErr.code != .appCancel {
                    self.showFormError("Authentication failed: \(laErr.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Smooth View Transitions

    private func showFormView(animated: Bool = true) {
        window.title = "SSH VPN Connect"
        setFormIndicatorState(.disconnected)
        refreshSavedPasswordButton()
        let targetSize = NSSize(width: 472, height: 508)

        if !animated {
            statusContainer.isHidden = true
            formContainer.isHidden = false
            formContainer.alphaValue = 1.0
            resizeWindow(to: targetSize, animated: false)
            return
        }

        formContainer.alphaValue = 0.0
        formContainer.isHidden = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            statusContainer.animator().alphaValue = 0.0
            formContainer.animator().alphaValue = 1.0
            resizeWindow(to: targetSize, animated: true)
        }, completionHandler: {
            self.statusContainer.isHidden = true
            self.statusContainer.alphaValue = 1.0
        })
    }

    private func showStatusView(ip: String, animated: Bool = true) {
        serverValueLabel.stringValue = currentServerLabel.isEmpty ? "Active SSH Tunnel" : currentServerLabel
        sniValueLabel.stringValue = currentSNI.isEmpty ? "None (Direct SSH)" : currentSNI
        networkValueLabel.stringValue = "\(currentService) (SOCKS 127.0.0.1:\(currentSocksPort))"
        ipValueLabel.stringValue = ip
        window.title = "SSH VPN Active"
        let targetSize = NSSize(width: 472, height: 306)

        if !animated {
            formContainer.isHidden = true
            statusContainer.isHidden = false
            statusContainer.alphaValue = 1.0
            resizeWindow(to: targetSize, animated: false)
            return
        }

        statusContainer.alphaValue = 0.0
        statusContainer.isHidden = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            formContainer.animator().alphaValue = 0.0
            statusContainer.animator().alphaValue = 1.0
            resizeWindow(to: targetSize, animated: true)
        }, completionHandler: {
            self.formContainer.isHidden = true
            self.formContainer.alphaValue = 1.0
        })
    }

    private func resizeWindow(to contentSize: NSSize, animated: Bool) {
        let newFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize))
        var frame = window.frame
        let dy = newFrame.height - frame.height
        frame.size = newFrame.size
        frame.origin.y -= dy
        if animated {
            window.animator().setFrame(frame, display: true)
        } else {
            window.setFrame(frame, display: true)
        }
    }

    // MARK: - Window Close Handling

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isTunnelRunning() {
            let alert = NSAlert()
            alert.messageText = "SSH VPN is still connected"
            alert.informativeText = "Do you want to minimize to the Dock or disconnect the VPN?"
            alert.addButton(withTitle: "Minimize")
            alert.addButton(withTitle: "Disconnect & Quit")
            alert.addButton(withTitle: "Cancel")
            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                window.miniaturize(nil)
                return false
            case .alertSecondButtonReturn:
                stopTunnel()
                notify(title: "SSH VPN Disconnected", message: "SOCKS proxy turned OFF.")
                NSApp.terminate(nil)
                return true
            default:
                return false
            }
        }
        NSApp.terminate(nil)
        return true
    }

    // MARK: - Validation


    private func resolveOpenSSLBinary() -> String {
        let candidates = [
            "/opt/homebrew/bin/openssl",
            "/usr/local/bin/openssl",
            "/usr/bin/openssl"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "/usr/bin/openssl"
    }

    private func buildTLSProxyCommands(sni: String) -> [String] {
        let bin = resolveOpenSSLBinary()
        let sniArg = sni.isEmpty ? "" : " -servername \(sni)"
        let base = "\(bin) s_client -quiet -no_ign_eof -connect %h:%p\(sniArg)"
        var cmds = [
            base,
            "\(base) -tls1_2",
            "\(base) -tls1_3"
        ]
        if bin != "/usr/bin/openssl" {
            cmds.append("\(base) -tls1_1 -cipher DEFAULT:@SECLEVEL=0")
            cmds.append("\(base) -tls1 -cipher DEFAULT:@SECLEVEL=0")
        } else {
            cmds.append("\(base) -tls1_1")
            cmds.append("\(base) -tls1")
        }
        return cmds
    }

    private func isTLSProtocolError(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("protocol version")
            || lower.contains("unsupported protocol")
            || lower.contains("no protocols available")
            || lower.contains("handshake failure")
    }

    private func friendlyConnectionError(_ raw: String, port: String, sni: String) -> String {
        let lower = raw.lowercased()
        if !sni.isEmpty && (lower.contains("wrong version number") || lower.contains("validate_record_header")) {
            return "Port \(port) did not respond with TLS/SSL for SNI (\(sni)). Use your TLS/stunnel port (e.g. 443), or clear SNI for plain SSH."
        }
        if !sni.isEmpty && lower.contains("protocol version") {
            return "TLS version mismatch with \(sni) on port \(port) after trying default, TLS 1.2, 1.3, 1.1, and 1.0."
        }
        if lower.contains("connection refused") {
            return "Connection refused on port \(port). Verify the server is running and accepts connections on this port."
        }
        if lower.contains("permission denied") || lower.contains("authentication") {
            return "Authentication failed. Double-check your username, password, or SSH key."
        }
        if sni.isEmpty && (port == "443" || port == "444" || port == "8443") &&
            (lower.contains("kex_exchange_identification") || lower.contains("connection closed") || lower.contains("banner exchange")) {
            return "Port \(port) appears to expect TLS/SSL. Switch Port to your plain SSH port (usually 22), or enter your SNI host."
        }
        return raw.isEmpty ? "Connection failed or authentication rejected." : String(raw.prefix(240))
    }

    private func isValidHostname(_ value: String) -> Bool {
        let pattern = "^[A-Za-z0-9.-]+$"
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    private func isValidPort(_ value: String) -> Bool {
        guard let num = Int(value) else { return false }
        return num >= 1 && num <= 65535
    }

    // MARK: - Actions

    @objc private func handleCheckIP() {
        refreshPublicIP()
    }

    @objc private func handleDisconnect() {
        disconnectButton.isEnabled = false
        stopTunnel()
        notify(title: "SSH VPN Disconnected", message: "SOCKS proxy turned OFF.")
        disconnectButton.isEnabled = true
        formStatusLabel.isHidden = true
        showFormView(animated: true)
    }

    @objc private func handleConnect() {
        let host = hostField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var port = portField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = userField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = passField.stringValue
        var socks = socksField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let sni = sniField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldSavePass = savePasswordCheck.isOn

        if port.isEmpty { port = "22" }
        if socks.isEmpty { socks = "1080" }

        guard !host.isEmpty else {
            showFormError("Server IP or Hostname cannot be empty.")
            return
        }
        guard !user.isEmpty else {
            showFormError("Username cannot be empty.")
            return
        }
        if !sni.isEmpty && !isValidHostname(sni) {
            showFormError("SNI can only contain letters, numbers, dots (.), and hyphens (-).")
            return
        }
        guard isValidPort(port) else {
            showFormError("SSH Port must be a number between 1 and 65535.")
            return
        }
        guard isValidPort(socks) else {
            showFormError("Local SOCKS5 Port must be a number between 1 and 65535.")
            return
        }

        let account = "\(user)@\(host):\(port)"
        saveLastConfig(host: host, port: port, user: user, socks: socks, sni: sni)
        formStatusLabel.isHidden = true
        setFormEnabled(false)
        connectButton.title = "Connecting..."
        connectButton.setPulsing(true)
        setFormIndicatorState(.connecting)
        formSpinner.startAnimation(nil)

        let modeDesc = sni.isEmpty ? "Connecting to \(account)..." : "Connecting via TLS SNI (\(sni)) to \(host):\(port)..."
        notify(title: "SSH VPN Connect", message: modeDesc)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            self.stopTunnel()

            if self.isPortOpen(port: socks) {
                DispatchQueue.main.async {
                    self.resetConnectButtonState(to: .error)
                    self.showFormError("Local SOCKS5 port \(socks) is already in use by another app. Try another port (e.g. 1081).")
                }
                return
            }

            let svc = self.detectService()
            let serverLabel = account
            try? svc.write(toFile: self.svcFile, atomically: true, encoding: .utf8)
            let meta = "SERVER=\(serverLabel)\nSOCKS=\(socks)\nSNI=\(sni)\n"
            try? meta.write(toFile: self.metaFile, atomically: true, encoding: .utf8)
            try? "".write(toFile: self.errFile, atomically: true, encoding: .utf8)

            let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("sshvpn.\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            var env = ProcessInfo.processInfo.environment
            var askpassArgs: [String] = []
            if !pass.isEmpty {
                let askpassURL = tmpDir.appendingPathComponent("askpass.sh")
                let script = "#!/bin/sh\nprintf '%s\\n' \"$SSH_VPN_PASS\"\n"
                try? script.write(to: askpassURL, atomically: true, encoding: .utf8)
                try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpassURL.path)

                env["SSH_VPN_PASS"] = pass
                env["DISPLAY"] = ":0"
                env["SSH_ASKPASS"] = askpassURL.path
                env["SSH_ASKPASS_REQUIRE"] = "force"
                askpassArgs = ["-o", "NumberOfPasswordPrompts=1"]
            } else {
                askpassArgs = ["-o", "BatchMode=yes"]
            }

            let isCommonTLSPort = (port == "443" || port == "444" || port == "8443")
            let proxyCommands: [String?]
            if sni.isEmpty && isCommonTLSPort {
                proxyCommands = [nil] + self.buildTLSProxyCommands(sni: "").map { Optional($0) }
            } else if sni.isEmpty {
                proxyCommands = [nil]
            } else {
                proxyCommands = self.buildTLSProxyCommands(sni: sni).map { Optional($0) }
            }
            var ready = false
            var firstTLSError: String?

            for (attemptIdx, proxyCmd) in proxyCommands.enumerated() {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
                var args = [
                    "-D", "127.0.0.1:\(socks)",
                    "-C", "-N",
                    "-o", "StrictHostKeyChecking=accept-new",
                    "-o", "ConnectTimeout=15",
                    "-o", "ExitOnForwardFailure=yes",
                    "-o", "ServerAliveInterval=30",
                    "-o", "ServerAliveCountMax=3"
                ]

                if let proxyCmd = proxyCmd {
                    args += ["-o", "ProxyCommand=\(proxyCmd)"]
                }
                args += askpassArgs
                args += ["-p", port, "\(user)@\(host)"]
                process.arguments = args
                process.environment = env

                FileManager.default.createFile(atPath: self.errFile, contents: nil)
                let errHandle = FileHandle(forWritingAtPath: self.errFile)
                if let errHandle = errHandle {
                    process.standardError = errHandle
                }
                defer { try? errHandle?.close() }
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    self.stopTunnel()
                    DispatchQueue.main.async {
                        self.resetConnectButtonState(to: .error)
                        self.showFormError("Failed to start ssh: \(error.localizedDescription)")
                    }
                    return
                }

                let pid = process.processIdentifier
                try? "\(pid)\n".write(toFile: self.pidFile, atomically: true, encoding: .utf8)

                let maxTicks = sni.isEmpty ? 34 : 50
                var exitedEarly = false
                for _ in 0..<maxTicks {
                    if !process.isRunning {
                        exitedEarly = true
                        break
                    }
                    if self.isPortOpen(port: socks) {
                        ready = true
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.5)
                }

                if ready {
                    break
                }

                if exitedEarly {
                    let rawErr = (try? String(contentsOfFile: self.errFile, encoding: .utf8)) ?? ""
                    let cleanErr = rawErr
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)

                    if firstTLSError == nil && !cleanErr.isEmpty {
                        firstTLSError = cleanErr
                    }

                    let lowerErr = cleanErr.lowercased()
                    let plainNeedsTLS = (proxyCmd == nil && isCommonTLSPort && (
                        lowerErr.contains("kex_exchange_identification")
                        || lowerErr.contains("connection closed")
                        || lowerErr.contains("banner exchange")
                    ))
                    if attemptIdx < proxyCommands.count - 1 && (plainNeedsTLS || self.isTLSProtocolError(cleanErr)) {
                        self.stopTunnel()
                        continue
                    }

                    let finalErr = (self.isTLSProtocolError(cleanErr) ? firstTLSError : nil) ?? cleanErr
                    let msg = self.friendlyConnectionError(finalErr, port: port, sni: sni)
                    self.stopTunnel()
                    DispatchQueue.main.async {
                        self.resetConnectButtonState(to: .error)
                        self.showFormError(msg)
                    }
                    return
                }

                // Timed out waiting for port — stop without retrying
                break
            }

            if !ready {
                let rawErr = (try? String(contentsOfFile: self.errFile, encoding: .utf8)) ?? ""
                let cleanErr = rawErr
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self.stopTunnel()
                let timeoutMsg: String
                if !cleanErr.isEmpty {
                    timeoutMsg = self.friendlyConnectionError(cleanErr, port: port, sni: sni)
                } else if !sni.isEmpty {
                    timeoutMsg = "Timed out waiting for local SOCKS5 port \(socks). The TLS/SNI handshake with \(host):\(port) (SNI: \(sni)) did not finish — check the port, SNI host, and server reachability."
                } else {
                    timeoutMsg = "Timed out waiting for local SOCKS5 port \(socks). Check that \(host):\(port) is reachable."
                }
                DispatchQueue.main.async {
                    self.resetConnectButtonState(to: .error)
                    self.showFormError(timeoutMsg)
                }
                return
            }

            // Save or remove password securely in macOS Keychain ONLY after a successful connection
            if shouldSavePass && !pass.isEmpty {
                _ = KeychainHelper.savePassword(pass, account: account)
            } else if !shouldSavePass {
                KeychainHelper.deletePassword(account: account)
            }

            self.runCommand("/usr/sbin/networksetup", ["-setsocksfirewallproxy", svc, "127.0.0.1", socks])
            self.runCommand("/usr/sbin/networksetup", ["-setsocksfirewallproxystate", svc, "on"])

            let ip = self.checkIP(socksPort: socks)
            self.notify(title: "SSH VPN Connected", message: "Public IP: \(ip)")

            DispatchQueue.main.async {
                self.passField.stringValue = ""
                self.resetConnectButtonState(to: .disconnected)
                self.currentService = svc
                self.currentSocksPort = socks
                self.currentServerLabel = serverLabel
                self.currentSNI = sni
                self.showStatusView(ip: ip, animated: true)
            }
        }
    }

    private func resetConnectButtonState(to indicator: FormIndicatorState) {
        formSpinner.stopAnimation(nil)
        connectButton.setPulsing(false)
        connectButton.title = "Connect"
        setFormIndicatorState(indicator)
        setFormEnabled(true)
    }

    private func setFormEnabled(_ enabled: Bool) {
        allInputBoxes.forEach { $0.isEnabled = enabled }
        savePasswordCheck.isEnabled = enabled
        useSavedButton.isEnabled = enabled
        connectButton.isEnabled = enabled
    }

    private func showFormError(_ msg: String) {
        formStatusLabel.stringValue = msg
        formStatusLabel.isHidden = false
        setFormIndicatorState(.error)
    }

    private func refreshPublicIP() {
        checkIPButton.isEnabled = false
        statusSpinner.startAnimation(nil)
        ipValueLabel.stringValue = "Checking..."
        let socks = currentSocksPort
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let ip = self.checkIP(socksPort: socks)
            DispatchQueue.main.async {
                self.ipValueLabel.stringValue = ip
                self.statusSpinner.stopAnimation(nil)
                self.checkIPButton.isEnabled = true
            }
        }
    }

    // MARK: - Config & Tunnel Helpers

    private func loadLastConfig() {
        var host = ""
        var port = "22"
        var user = "root"
        var socks = "1080"
        var sni = ""

        if let content = try? String(contentsOfFile: confFile, encoding: .utf8) {
            for line in content.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                switch parts[0] {
                case "HOST": host = parts[1]
                case "PORT": port = parts[1]
                case "USER": user = parts[1]
                case "SOCKS": socks = parts[1]
                case "SNI": sni = parts[1]
                default: break
                }
            }
        }

        hostField.stringValue = host
        portField.stringValue = port
        userField.stringValue = user
        socksField.stringValue = socks
        sniField.stringValue = sni
    }

    private func saveLastConfig(host: String, port: String, user: String, socks: String, sni: String) {
        let content = "HOST=\(host)\nPORT=\(port)\nUSER=\(user)\nSOCKS=\(socks)\nSNI=\(sni)\n"
        try? content.write(toFile: confFile, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: confFile)
    }

    private func loadRunningMeta() {
        currentService = detectService()
        currentSocksPort = "1080"
        currentServerLabel = "Active SSH Tunnel"
        currentSNI = ""

        if let svc = try? String(contentsOfFile: svcFile, encoding: .utf8) {
            let trimmed = svc.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { currentService = trimmed }
        }
        if let meta = try? String(contentsOfFile: metaFile, encoding: .utf8) {
            for line in meta.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                switch parts[0] {
                case "SERVER": currentServerLabel = parts[1]
                case "SOCKS": currentSocksPort = parts[1]
                case "SNI": currentSNI = parts[1]
                default: break
                }
            }
        }
    }

    private func isTunnelRunning() -> Bool {
        guard let str = try? String(contentsOfFile: pidFile, encoding: .utf8),
              let pid = Int32(str.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return kill(pid, 0) == 0
    }

    private func stopTunnel() {
        if let str = try? String(contentsOfFile: pidFile, encoding: .utf8),
           let pid = Int32(str.trimmingCharacters(in: .whitespacesAndNewlines)) {
            if kill(pid, 0) == 0 {
                runCommand("/usr/bin/pkill", ["-TERM", "-P", "\(pid)"])
                kill(pid, SIGTERM)
                Thread.sleep(forTimeInterval: 0.4)
                if kill(pid, 0) == 0 {
                    runCommand("/usr/bin/pkill", ["-KILL", "-P", "\(pid)"])
                    kill(pid, SIGKILL)
                }
            }
        }
        try? FileManager.default.removeItem(atPath: pidFile)

        var svc = detectService()
        if let saved = try? String(contentsOfFile: svcFile, encoding: .utf8) {
            let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { svc = trimmed }
        }
        try? FileManager.default.removeItem(atPath: svcFile)
        runCommand("/usr/sbin/networksetup", ["-setsocksfirewallproxystate", svc, "off"])
        try? FileManager.default.removeItem(atPath: errFile)
        try? FileManager.default.removeItem(atPath: metaFile)
    }

    private func detectService() -> String {
        let out = runCommandOutput("/usr/sbin/networksetup", ["-listallnetworkservices"])
        let lines = out.split(separator: "\n").dropFirst().map(String.init).filter { !$0.hasPrefix("*") }
        if let wifi = lines.first(where: { $0.caseInsensitiveCompare("Wi-Fi") == .orderedSame }) {
            return wifi
        }
        return lines.first ?? "Wi-Fi"
    }

    private func isPortOpen(port: String) -> Bool {
        guard let portNum = UInt16(port) else { return false }
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = portNum.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    private func checkIP(socksPort: String) -> String {
        for url in ["https://ifconfig.me", "https://api.ipify.org"] {
            let out = runCommandOutput("/usr/bin/curl", ["--socks5-hostname", "127.0.0.1:\(socksPort)", "--max-time", "6", "-s", url])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !out.isEmpty {
                return out
            }
        }
        return "Unknown"
    }

    private func notify(title: String, message: String) {
        let script = """
        on run argv
          display notification (item 2 of argv) with title (item 1 of argv)
        end run
        """
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script, title, message]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
    }

    private func runCommand(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    private func runCommandOutput(_ path: String, _ args: [String]) -> String {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
