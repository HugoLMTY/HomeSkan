import ARKit
import RoomPlan
import UIKit

struct ScanError: Error {
    let code: String
    let message: String

    static let cancelled = ScanError(code: "CANCELLED", message: "The scan was cancelled.")
}

/// What the scan screen hands back to the caller.
struct ScanOutcome {
    /// The `RoomSerializer` format.
    let room: [String: Any]
    /// Set when the scan is set aside: the identifier of the draft to reopen later.
    let draftId: String?
    /// Set when a finished scan keeps its place's map: the identifier to pass back to update it.
    let mapId: String?
    /// False if ARKit could not save the place: the draft can then only be finished.
    let resumable: Bool
    let segments: Int
    /// Parts RoomPlan could not build (too short, for example) and that are not in `room`.
    let skipped: Int
    /// Where the iPhone was on Earth at the start of a **new** scan (see `ScanLocator`); `nil` without a position, and for a resume or an update.
    var geo: [String: Any]? = nil
}

/// Full-screen scan screen: `RoomCaptureView` does the guidance and the rendering, we add the controls —
/// Cancel, Pause / Resume, Finish or Set aside, then Use this scan once the result is computed — and, during the scan,
/// **Tag**: a crosshair at the centre of the preview and a menu of the objects RoomPlan does not recognise (barrel, barricade…), placed at the point
/// aimed at (`ScanTagger.swift`). An object tagged by its two ends needs a second tap, on the other end. Beside it, a button turns the
/// iPhone's **torch** on or off (`ScanTorch.swift`), for scanning a dark place; it goes off when the scan stops.
///
/// A pause stops the RoomPlan session while keeping the ARKit session running (iOS 17): resuming starts a
/// session again in the same world frame. Each pass yields a part; at the end, `StructureBuilder` merges them.
/// "Set aside" saves the parts and the place's ARKit map, to resume another day: we then
/// relocalize with that map before restarting the session (WWDC23, "Explore enhancements to RoomPlan").
/// A finished scan also keeps the place's map. With `updating`, we relocalize against it and only return the
/// parts scanned now: the app substitutes them for what was there (as HomeSku does in `src/lib/room/update.ts`).
@available(iOS 16.0, *)
final class RoomScanViewController: UIViewController, RoomCaptureViewDelegate {
    /// Called only once: with the result, or with the error (including `CANCELLED`).
    var onFinish: ((Result<ScanOutcome, ScanError>) -> Void)?

    private enum Phase: Equatable {
        /// Resuming a draft: we look for the place with the saved map.
        case locating
        case scanning
        case paused
        case busy(String)
        case review
    }

    /// Past this delay, we offer to give up on finding the place.
    private static let locateTimeout: TimeInterval = 30

    private var captureView: RoomCaptureView!
    private let configuration = RoomCaptureSession.Configuration()
    private let dimView = UIView()
    /// The button bar, below the preview: the preview stops at its top edge, the buttons don't cover it.
    private let controlsBar = UIView()
    private let statusPill = UIView()
    private let statusLabel = UILabel()
    private let buttons = UIStackView()
    private let cancelButton = UIButton(configuration: .filled())
    private let primaryButton = UIButton(configuration: .filled())
    private let secondaryButton = UIButton(configuration: .filled())
    private let tertiaryButton = UIButton(configuration: .filled())
    /// Top right during the scan: the menu of objects to tag (or, while waiting for a barricade's other end, that second point).
    private let tagButton = UIButton(configuration: .filled())
    /// The torch, left of the "Tag" button: on or off. Both are in `topRight`, which tightens when one is hidden.
    private let torchButton = UIButton(configuration: .filled())
    private let topRight = UIStackView()
    /// What we asked of the torch: ARKit may turn it off when it (re)starts its session, so we turn it back on (`reapplyTorch`).
    private var torchOn = false
    /// The crosshair, at the centre of the preview (the centre of the camera image): this is the point the LiDAR hits when tagging.
    private let crosshair = UIImageView(image: UIImage(systemName: "plus.viewfinder"))

    /// The objects tagged during this scan (and those of a resumed draft), rendered with the room.
    private var tags: [ScanTag]
    /// The first end of an object tagged by its two ends: we wait for the second.
    private var pendingTag: (kind: TagKind, point: simd_float3, look: simd_float2)?
    /// What the pill says right after a tag (then it goes back to its usual text).
    private var tagMessage: String?
    private var tagMessageTimer: Timer?

    private var phase: Phase = .scanning {
        didSet { updateControls() }
    }
    private var isRunning = false
    private var isFinished = false
    private var didStart = false
    /// The next session end is a pause, not the end of the scan.
    private var isPausing = false
    private var result: CapturedRoom?

    /// Parts already built: those of a resumed draft, then those of this visit once passed to RoomBuilder.
    private var built: [CapturedRoom]
    /// Parts of this visit, as RoomPlan returned them.
    private var pending: [CapturedRoomData] = []
    private var skipped = 0
    private let draftId: String?
    private let worldMap: ARWorldMap?
    private let canPause: Bool
    /// Updating a finished scan: we only return what is scanned now, and we don't set it aside.
    private let updating: Bool
    private let appearance: ScanAppearance
    /// Reading of the ARKit map, started at the end of the scan while the session is still running.
    private var placeTask: Task<ARWorldMap?, Never>?
    /// The scan's position (GPS and world heading), taken at the start of a new scan: not for a resume or an update, whose world is that of the original scan.
    private let locator: ScanLocator?

    private var locateTimer: Timer?
    private var locateStart = Date()
    private var offeredToGiveUp = false

    private var segmentCount: Int { built.count + pending.count }

    init(
        resuming rooms: [CapturedRoom] = [], worldMap: ARWorldMap? = nil, draftId: String? = nil,
        updating: Bool = false, tags: [ScanTag] = [], appearance: ScanAppearance = ScanAppearance()
    ) {
        self.appearance = appearance
        self.tags = tags
        built = rooms
        self.worldMap = worldMap
        self.draftId = draftId
        self.updating = updating
        locator = draftId == nil ? ScanLocator() : nil
        if #available(iOS 17.0, *) {
            canPause = true
        } else {
            canPause = false
        }
        super.init(nibName: nil, bundle: nil)
    }

    // `RoomCaptureViewDelegate` inherits from `NSCoding`, which makes this initializer required.
    required init?(coder: NSCoder) {
        built = []
        tags = []
        worldMap = nil
        draftId = nil
        updating = false
        appearance = ScanAppearance()
        canPause = false
        locator = nil
        super.init(coder: coder)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // The preview goes from the top of the screen to the button bar (see `layoutControls`), not all the way down: otherwise the primary button
        // covers the bottom of what the camera shows.
        captureView = RoomCaptureView(frame: view.bounds)
        captureView.delegate = self
        captureView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(captureView)

        dimView.translatesAutoresizingMaskIntoConstraints = false
        dimView.backgroundColor = .black
        dimView.alpha = 0
        dimView.isUserInteractionEnabled = false
        view.addSubview(dimView)

        layoutControls()
        updateControls()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else { return }
        didStart = true
        if let worldMap {
            beginLocating(with: worldMap)
        } else {
            startCapture()
        }
    }

    override var prefersStatusBarHidden: Bool { true }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if torchOn { setTorch(false) }
    }

    // MARK: - Controls

    private func layoutControls() {
        // The primary button's colours are those of the app theme (`primary` and `primary-foreground` tokens).
        let primary = appearance.primary
        let primaryText = appearance.primaryForeground
        let translucent = UIColor.black.withAlphaComponent(0.55)
        // The bar's buttons sit on black: a translucent black background would be invisible on them.
        let onBar = UIColor.white.withAlphaComponent(0.16)

        cancelButton.configuration?.title = appearance.text("cancel", "Cancel")
        cancelButton.configuration?.baseBackgroundColor = translucent
        cancelButton.configuration?.baseForegroundColor = .white
        cancelButton.configuration?.cornerStyle = .capsule
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        tagButton.configuration?.baseBackgroundColor = translucent
        tagButton.configuration?.baseForegroundColor = .white
        tagButton.configuration?.cornerStyle = .capsule
        tagButton.configuration?.image = UIImage(systemName: "mappin.and.ellipse")
        tagButton.configuration?.imagePadding = 6
        tagButton.addTarget(self, action: #selector(tagTapped), for: .primaryActionTriggered)

        torchButton.configuration?.cornerStyle = .capsule
        torchButton.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        torchButton.addTarget(self, action: #selector(torchTapped), for: .touchUpInside)
        torchButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        topRight.axis = .horizontal
        topRight.spacing = 8
        topRight.alignment = .center
        topRight.addArrangedSubview(torchButton)
        topRight.addArrangedSubview(tagButton)

        crosshair.tintColor = .white
        crosshair.contentMode = .scaleAspectFit
        crosshair.alpha = 0.9
        crosshair.isUserInteractionEnabled = false
        crosshair.layer.shadowColor = UIColor.black.cgColor
        crosshair.layer.shadowOpacity = 0.6
        crosshair.layer.shadowRadius = 2
        crosshair.layer.shadowOffset = .zero

        style(primaryButton, background: primary, foreground: primaryText, action: #selector(primaryTapped))
        style(secondaryButton, background: onBar, foreground: .white, action: #selector(secondaryTapped))
        style(tertiaryButton, background: onBar, foreground: .white, action: #selector(tertiaryTapped))

        buttons.spacing = 12
        controlsBar.backgroundColor = .black
        arrangeButtons()

        statusPill.backgroundColor = translucent
        statusPill.layer.cornerRadius = 18
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = .white
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusPill.addSubview(statusLabel)

        controlsBar.addSubview(buttons)
        for subview in [controlsBar, cancelButton, buttons, statusPill, topRight, crosshair] {
            subview.translatesAutoresizingMaskIntoConstraints = false
        }
        for subview in [controlsBar, statusPill, cancelButton, topRight, crosshair] {
            view.addSubview(subview)
        }

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            captureView.topAnchor.constraint(equalTo: view.topAnchor),
            captureView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            captureView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            captureView.bottomAnchor.constraint(equalTo: controlsBar.topAnchor),

            dimView.topAnchor.constraint(equalTo: captureView.topAnchor),
            dimView.leadingAnchor.constraint(equalTo: captureView.leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: captureView.trailingAnchor),
            dimView.bottomAnchor.constraint(equalTo: captureView.bottomAnchor),

            // The bar extends to the screen edge (under the home indicator); its buttons stay inside the safe area.
            controlsBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlsBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlsBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controlsBar.topAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),

            buttons.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),

            cancelButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            cancelButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            topRight.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            topRight.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            topRight.leadingAnchor.constraint(greaterThanOrEqualTo: cancelButton.trailingAnchor, constant: 12),
            tagButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            torchButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),

            crosshair.centerXAnchor.constraint(equalTo: captureView.centerXAnchor),
            crosshair.centerYAnchor.constraint(equalTo: captureView.centerYAnchor),
            crosshair.widthAnchor.constraint(equalToConstant: 44),
            crosshair.heightAnchor.constraint(equalToConstant: 44),

            statusPill.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            statusPill.bottomAnchor.constraint(equalTo: controlsBar.topAnchor, constant: -12),
            statusPill.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 16),
            statusPill.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -16),

            statusLabel.topAnchor.constraint(equalTo: statusPill.topAnchor, constant: 8),
            statusLabel.bottomAnchor.constraint(equalTo: statusPill.bottomAnchor, constant: -8),
            statusLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -14)
        ])
    }

    private func style(_ button: UIButton, background: UIColor, foreground: UIColor, action: Selector) {
        button.configuration?.baseBackgroundColor = background
        button.configuration?.baseForegroundColor = foreground
        button.configuration?.cornerStyle = .large
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 16, leading: 24, bottom: 16, trailing: 24)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
    }

    /// Two buttons go side by side (the primary one on the right): the bar stays low and the preview keeps its room. Three stack.
    /// Hidden buttons leave the stack (they don't count in its height).
    private func arrangeButtons() {
        let shown = [primaryButton, secondaryButton, tertiaryButton].filter { !$0.isHidden }
        let sideBySide = shown.count == 2
        for button in [primaryButton, secondaryButton, tertiaryButton] {
            buttons.removeArrangedSubview(button)
            button.removeFromSuperview()
        }
        buttons.axis = sideBySide ? .horizontal : .vertical
        buttons.distribution = sideBySide ? .fillEqually : .fill
        // Side by side, the primary is last (on the right); stacked, it is on top.
        for button in sideBySide ? Array(shown.reversed()) : shown {
            buttons.addArrangedSubview(button)
        }
    }

    /// `title` set to `nil` hides the button.
    private func set(_ button: UIButton, title: String?, busy: Bool = false, enabled: Bool = true) {
        button.isHidden = title == nil
        button.configuration?.title = title
        button.configuration?.showsActivityIndicator = busy
        button.isEnabled = enabled
    }

    private func updateControls() {
        guard isViewLoaded else { return }

        var status: String?
        switch phase {
        case .locating:
            status = appearance.text("locating", "Point the camera at the place where you stopped")
            set(primaryButton, title: appearance.text("looking", "Looking for the place…"), busy: true, enabled: false)
            set(secondaryButton, title: offeredToGiveUp && !updating ? appearance.text("finishAsIs", "Finish with what I have") : nil)
            set(tertiaryButton, title: nil)
        case .scanning:
            if let tagMessage {
                status = tagMessage
            } else if updating && segmentCount == 0 {
                status = appearance.text("scanToUpdate", "Scan the area to update")
            } else {
                status = segmentCount > 0 ? appearance.text("part", "Part {n}", n: segmentCount + 1) : nil
            }
            set(primaryButton, title: appearance.text("done", "Done"))
            set(secondaryButton, title: canPause ? appearance.text("pause", "Pause") : nil)
            set(tertiaryButton, title: nil)
        case .paused:
            status = segmentCount == 1
                ? appearance.text("pausedOne", "Paused · {n} part captured", n: segmentCount)
                : appearance.text("pausedMany", "Paused · {n} parts captured", n: segmentCount)
            set(primaryButton, title: appearance.text("resume", "Resume scanning"))
            set(secondaryButton, title: appearance.text("done", "Done"))
            set(tertiaryButton, title: updating ? nil : appearance.text("saveLater", "Save and come back later"))
        case .busy(let title):
            set(primaryButton, title: title, busy: true, enabled: false)
            set(secondaryButton, title: nil)
            set(tertiaryButton, title: nil)
        case .review:
            set(primaryButton, title: appearance.text("useScan", "Use this scan"))
            set(secondaryButton, title: nil)
            set(tertiaryButton, title: nil)
        }

        arrangeButtons()
        updateTagButton()
        updateTorchButton()
        statusLabel.text = status
        statusPill.isHidden = status == nil
        if case .busy = phase {
            cancelButton.isEnabled = false
        } else {
            cancelButton.isEnabled = true
        }
        UIView.animate(withDuration: 0.2) {
            self.dimView.alpha = self.phase == .paused ? 0.65 : 0
        }
    }

    @objc private func primaryTapped() {
        switch phase {
        case .scanning: finishTapped()
        case .paused: resumeTapped()
        case .review:
            if let room = result {
                phase = .busy(appearance.text("saving", "Saving…"))
                Task { await finishReview(room) }
            }
        case .locating, .busy: break
        }
    }

    @objc private func secondaryTapped() {
        switch phase {
        case .scanning: pauseTapped()
        case .paused, .locating: finishTapped()
        case .busy, .review: break
        }
    }

    @objc private func tertiaryTapped() {
        guard phase == .paused else { return }
        phase = .busy(appearance.text("saving", "Saving…"))
        Task { await saveForLater() }
    }

    @objc private func cancelTapped() {
        switch phase {
        case .busy: break
        case .locating: leave()
        case .scanning, .paused, .review: confirmDiscard()
        }
    }

    // MARK: - Torch

    /// The torch is used as long as we look through the camera: while finding the place, scanning, paused (to aim at what we'll resume). Once the plan is
    /// computed, it goes off. An iPhone without a torch has no button.
    private func updateTorchButton() {
        let looking: Bool
        switch phase {
        case .locating, .scanning, .paused: looking = true
        case .busy, .review: looking = false
        }
        if case .review = phase, torchOn { setTorch(false) }
        torchButton.isHidden = !looking || !ScanTorch.exists
        torchButton.configuration?.image = UIImage(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
        torchButton.configuration?.baseBackgroundColor = torchOn ? appearance.primary : UIColor.black.withAlphaComponent(0.55)
        torchButton.configuration?.baseForegroundColor = torchOn ? appearance.primaryForeground : .white
        torchButton.accessibilityLabel = torchOn
            ? appearance.text("torchTurnOff", "Turn the light off")
            : appearance.text("torchTurnOn", "Turn the light on")
        torchButton.accessibilityTraits = torchOn ? [.button, .selected] : .button
    }

    @objc private func torchTapped() {
        let next = !torchOn
        if setTorch(next) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else {
            say(appearance.text("torchUnavailable", "The light cannot be turned on right now"), success: false)
        }
    }

    /// Turns the torch on or off and remembers it; false if the iPhone refused (the torch then keeps its state).
    @discardableResult
    private func setTorch(_ on: Bool) -> Bool {
        guard ScanTorch.set(on) || !on else { return false }
        torchOn = on
        updateTorchButton()
        return true
    }

    /// ARKit turns the torch off when it (re)starts its session: we turn it back on once the session is running, if it had been on.
    private func reapplyTorch() {
        guard torchOn else { return }
        for delay in [0.4, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.torchOn, !self.isFinished, !ScanTorch.isOn else { return }
                ScanTorch.set(true)
            }
        }
    }

    // MARK: - Tagging objects

    private func label(of kind: TagKind) -> String {
        appearance.text("tag.\(kind.id)", kind.fallback)
    }

    /// The "Tag" button is only there during the scan. It opens the type menu; when we wait for an object's other end, a tap
    /// tags that end (and the menu, on long press, lets you give up).
    private func updateTagButton() {
        let scanning = phase == .scanning
        tagButton.isHidden = !scanning
        crosshair.isHidden = !scanning
        if let pending = pendingTag {
            tagButton.configuration?.title = appearance.text("tagOtherEnd", "Tag the other end")
            tagButton.configuration?.baseBackgroundColor = appearance.primary
            tagButton.configuration?.baseForegroundColor = appearance.primaryForeground
            tagButton.showsMenuAsPrimaryAction = false
            tagButton.menu = UIMenu(children: [
                UIAction(title: appearance.text("tagCancel", "Cancel this tag"), image: UIImage(systemName: "xmark"), attributes: .destructive) {
                    [weak self] _ in self?.cancelPendingTag()
                }
            ])
            tagButton.accessibilityHint = label(of: pending.kind)
            return
        }
        tagButton.configuration?.title = tags.isEmpty
            ? appearance.text("tag", "Tag")
            : appearance.text("tagCount", "Tag ({n})", n: tags.count)
        tagButton.configuration?.baseBackgroundColor = UIColor.black.withAlphaComponent(0.55)
        tagButton.configuration?.baseForegroundColor = .white
        tagButton.accessibilityHint = appearance.text("tagHint", "Aim at the object with the crosshair, then choose what it is")
        var items: [UIMenuElement] = TagKind.all.map { kind in
            UIAction(title: label(of: kind), image: UIImage(systemName: kind.twoPoints ? "arrow.left.and.right" : "smallcircle.filled.circle")) {
                [weak self] _ in self?.tag(kind)
            }
        }
        if !tags.isEmpty {
            items.append(UIMenu(options: .displayInline, children: [
                UIAction(title: appearance.text("tagUndo", "Remove the last tag"), image: UIImage(systemName: "arrow.uturn.backward")) {
                    [weak self] _ in self?.undoTag()
                }
            ]))
        }
        tagButton.menu = UIMenu(title: appearance.text("tagMenu", "Aim at it, then choose"), children: items)
        tagButton.showsMenuAsPrimaryAction = true
    }

    /// A tap on the button while waiting for the other end: that end.
    @objc private func tagTapped() {
        guard pendingTag != nil, phase == .scanning else { return }
        completePendingTag()
    }

    private func tag(_ kind: TagKind) {
        guard phase == .scanning else { return }
        guard let aim = ScanAim.aim(captureView.captureSession.arSession) else {
            say(appearance.text("tagMissed", "Nothing under the crosshair: move closer and aim at the object"), success: false)
            return
        }
        if kind.twoPoints {
            pendingTag = (kind, aim.point, aim.look)
            say(appearance.text("tagFirstEnd", "Now aim at the other end of the {type}").replacingOccurrences(of: "{type}", with: label(of: kind).lowercased()), success: true, keep: true)
            return
        }
        add(ScanTag(id: UUID().uuidString, type: kind.id, at: aim.point.doubles, end: nil, look: [Double(aim.look.x), Double(aim.look.y)]))
    }

    private func completePendingTag() {
        guard let pending = pendingTag else { return }
        guard let aim = ScanAim.aim(captureView.captureSession.arSession) else {
            say(appearance.text("tagMissed", "Nothing under the crosshair: move closer and aim at the object"), success: false, keep: true)
            return
        }
        pendingTag = nil
        // The first end's look direction says which side the object is on; the app places its front face between the two ends.
        add(ScanTag(
            id: UUID().uuidString, type: pending.kind.id, at: pending.point.doubles, end: aim.point.doubles,
            look: [Double(pending.look.x + aim.look.x), Double(pending.look.y + aim.look.y)]))
    }

    private func cancelPendingTag() {
        pendingTag = nil
        say(nil, success: true)
    }

    private func add(_ tag: ScanTag) {
        tags.append(tag)
        let kind = TagKind.all.first { $0.id == tag.type }
        say(
            appearance.text("tagged", "{type} tagged", n: tags.count).replacingOccurrences(of: "{type}", with: kind.map(label(of:)) ?? tag.type),
            success: true)
    }

    private func undoTag() {
        guard !tags.isEmpty else { return }
        tags.removeLast()
        say(appearance.text("tagRemoved", "Last tag removed"), success: true)
    }

    /// Reports what just happened in the pill (and with a vibration), then restores its usual text after a few seconds;
    /// `keep`: the text stays (we are waiting for the other end).
    private func say(_ message: String?, success: Bool, keep: Bool = false) {
        tagMessageTimer?.invalidate()
        tagMessage = message
        if message != nil {
            UINotificationFeedbackGenerator().notificationOccurred(success ? .success : .error)
        }
        if message != nil && !keep {
            tagMessageTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.pendingTag == nil else { return }
                    self.tagMessage = nil
                    self.updateControls()
                }
            }
        }
        updateControls()
    }

    /// The room handed back to the caller, with the tagged objects.
    private func withTags(_ room: [String: Any]) -> [String: Any] {
        guard !tags.isEmpty else { return room }
        var room = room
        room["tags"] = tags.map(\.json)
        return room
    }

    // MARK: - Session

    private func startCapture() {
        isPausing = false
        phase = .scanning
        isRunning = true
        captureView.captureSession.run(configuration: configuration)
        reapplyTorch()
        // On first start only (`ScanLocator.start` does not restart): resuming after a pause keeps the position from the start.
        locator?.start(session: captureView.captureSession.arSession)
    }

    private func stopSession(keepingARSession: Bool) {
        guard isRunning else { return }
        isRunning = false
        if #available(iOS 17.0, *) {
            captureView.captureSession.stop(pauseARSession: !keepingARSession)
        } else {
            captureView.captureSession.stop()
        }
    }

    private func pauseTapped() {
        pendingTag = nil
        tagMessage = nil
        isPausing = true
        phase = .busy(appearance.text("pausing", "Pausing…"))
        // RoomCaptureView hands control back in `captureView(shouldPresent:)`, which stores the part and goes to pause.
        stopSession(keepingARSession: true)
    }

    private func resumeTapped() {
        startCapture()
    }

    private func finishTapped() {
        pendingTag = nil
        tagMessage = nil
        isPausing = false
        phase = .busy(appearance.text("building", "Building the plan…"))
        if isRunning {
            // Without a previous part, `captureView(shouldPresent:)` lets RoomCaptureView compute the plan and show it.
            // The ARKit session keeps running while the place's map is read; `finish` pauses it.
            stopSession(keepingARSession: true)
        } else {
            Task { await finishMerged() }
        }
        capturePlace()
    }

    /// The place's map is read while the session runs, and can take a while: we request it as soon as the scan ends.
    /// Without iOS 17 we keep no place (no resume or update). `nil` if ARKit has no map.
    private func capturePlace() {
        guard canPause, placeTask == nil else { return }
        let session = captureView.captureSession.arSession
        placeTask = Task { try? await session.currentWorldMap() }
    }

    /// Keeps the map of a finished scan, so it can be updated; returns the place's identifier, or `nil`.
    /// Without a new map, that of a draft or an update remains valid.
    private func keepPlace(_ map: ARWorldMap?) -> String? {
        guard #available(iOS 17.0, *) else { return nil }
        let id = draftId ?? UUID().uuidString
        if let map, (try? RoomDraftStore.savePlace(id: id, map: map)) != nil { return id }
        if draftId != nil {
            if RoomDraftStore.keepPlace(id: id) { return id }
            RoomDraftStore.delete(id: id)
        }
        return nil
    }

    private func readPlace() async -> ARWorldMap? {
        guard let task = placeTask else { return nil }
        return await task.value
    }

    /// Resuming a draft: ARKit relocalizes with the saved map, then we restart RoomPlan in that frame.
    private func beginLocating(with map: ARWorldMap) {
        phase = .locating
        locateStart = Date()
        let tracking = ARWorldTrackingConfiguration()
        tracking.initialWorldMap = map
        captureView.captureSession.arSession.run(tracking, options: [.resetTracking, .removeExistingAnchors])
        reapplyTorch()
        locateTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.checkLocated() }
        }
    }

    private func checkLocated() {
        guard phase == .locating else {
            stopLocating()
            return
        }
        if case .normal = captureView.captureSession.arSession.currentFrame?.camera.trackingState {
            stopLocating()
            startCapture()
        } else if !offeredToGiveUp, Date().timeIntervalSince(locateStart) > Self.locateTimeout {
            offeredToGiveUp = true
            updateControls()
        }
    }

    private func stopLocating() {
        locateTimer?.invalidate()
        locateTimer = nil
    }

    private func confirmDiscard() {
        let message = draftId == nil
            ? appearance.text("discardAll", "Everything captured so far will be lost.")
            : appearance.text(
                "discardVisit", "What you captured since you came back will be lost. The saved scan stays as it was.")
        let alert = UIAlertController(
            title: appearance.text("discardTitle", "Discard this scan?"), message: message, preferredStyle: .alert)
        alert.overrideUserInterfaceStyle = .dark
        alert.addAction(UIAlertAction(title: appearance.text("keepScanning", "Keep scanning"), style: .cancel))
        alert.addAction(UIAlertAction(title: appearance.text("discard", "Discard"), style: .destructive) { [weak self] _ in self?.leave() })
        present(alert, animated: true)
    }

    private func leave() {
        stopLocating()
        stopSession(keepingARSession: false)
        captureView.captureSession.arSession.pause()
        finish(.failure(.cancelled))
    }

    /// The scan's position, or nothing: read once, at the end (it stops listening).
    private func currentGeo() -> [String: Any]? {
        locator?.result()
    }

    private func finish(_ outcome: Result<ScanOutcome, ScanError>) {
        guard !isFinished else { return }
        isFinished = true
        // The torch is never left on after the scan.
        if torchOn { setTorch(false) }
        _ = locator?.result()
        stopLocating()
        captureView?.captureSession?.arSession.pause()
        onFinish?(outcome)
    }

    private func showProblem(_ message: String) {
        let alert = UIAlertController(
            title: appearance.text("saveFailedTitle", "Could not save the scan"), message: message, preferredStyle: .alert)
        alert.overrideUserInterfaceStyle = .dark
        alert.addAction(UIAlertAction(title: appearance.text("ok", "OK"), style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Parts

    /// Passes this visit's parts to RoomBuilder, one by one: a part that is too short is dropped and counted,
    /// it does not stop the others. Can be called several times.
    private func buildRooms() async -> [CapturedRoom] {
        let builder = RoomBuilder(options: [.beautifyObjects])
        for data in pending {
            do {
                built.append(try await builder.capturedRoom(from: data))
            } catch {
                skipped += 1
            }
        }
        pending = []
        return built
    }

    /// A single part: as is. Several: `StructureBuilder` realigns and merges them (iOS 17).
    private func merged(_ rooms: [CapturedRoom]) async throws -> [String: Any] {
        if rooms.count > 1, #available(iOS 17.0, *) {
            let structure = try await StructureBuilder(options: [.beautifyObjects]).capturedStructure(from: rooms)
            return RoomSerializer.serialize(structure)
        }
        return RoomSerializer.serialize(rooms[0])
    }

    private func finishMerged() async {
        let rooms = await buildRooms()
        guard !rooms.isEmpty else {
            finish(.failure(ScanError(
                code: "NOTHING_BUILT", message: "Nothing could be built from this scan. Scan a little longer and try again.")))
            return
        }
        do {
            let room = withTags(try await merged(rooms))
            let mapId = keepPlace(await readPlace())
            finish(.success(ScanOutcome(
                room: room, draftId: nil, mapId: mapId, resumable: false, segments: rooms.count, skipped: skipped, geo: currentGeo())))
        } catch {
            finish(.failure(ScanError(code: "SCAN_FAILED", message: error.localizedDescription)))
        }
    }

    /// The plan computed by RoomCaptureView, validated by the user: a single-part scan.
    private func finishReview(_ room: CapturedRoom) async {
        let mapId = keepPlace(await readPlace())
        finish(.success(ScanOutcome(
            room: withTags(RoomSerializer.serialize(room)), draftId: nil, mapId: mapId, resumable: false, segments: 1, skipped: 0, geo: currentGeo())))
    }

    /// Builds the parts, saves the draft (parts + ARKit map) and hands the partial plan back to the caller.
    private func saveForLater() async {
        guard #available(iOS 17.0, *) else { return }

        let rooms = await buildRooms()
        guard !rooms.isEmpty else {
            showProblem(appearance.text("nothingToSave", "Nothing has been captured yet, so there is nothing to save."))
            phase = .paused
            return
        }

        // The map is read while the session runs. Without it we still keep the parts, but the scan will have to be finished as is.
        let arSession = captureView.captureSession.arSession
        let map = try? await arSession.currentWorldMap()
        arSession.pause()

        let id = draftId ?? UUID().uuidString
        do {
            try RoomDraftStore.save(RoomDraft(id: id, rooms: rooms, worldMap: map, tags: tags))
            let room = withTags(try await merged(rooms))
            finish(.success(ScanOutcome(
                room: room, draftId: id, mapId: nil, resumable: map != nil, segments: rooms.count, skipped: skipped, geo: currentGeo())))
        } catch {
            showProblem(error.localizedDescription)
            phase = .paused
        }
    }

    // MARK: - RoomCaptureViewDelegate

    /// Yes for a single-part scan: the view computes the plan as soon as the session stops and shows it.
    /// No otherwise: the part is stored and this controller carries on (pause, merge).
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        if isFinished { return false }

        if let error = error {
            DispatchQueue.main.async { self.recover(from: error, data: roomDataForProcessing) }
            return false
        }

        if isPausing {
            DispatchQueue.main.async {
                self.pending.append(roomDataForProcessing)
                self.isPausing = false
                self.phase = .paused
            }
            return false
        }

        if segmentCount == 0 { return true }

        DispatchQueue.main.async {
            self.pending.append(roomDataForProcessing)
            Task { await self.finishMerged() }
        }
        return false
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        DispatchQueue.main.async {
            if let error = error {
                self.finish(.failure(ScanError(code: "SCAN_FAILED", message: error.localizedDescription)))
                return
            }
            self.result = processedResult
            self.phase = .review
        }
    }

    /// A RoomPlan error along the way (too hot, tracking lost…) must not cost the parts already taken.
    private func recover(from error: Error, data: CapturedRoomData) {
        guard !isFinished else { return }
        isRunning = false
        guard segmentCount > 0 else {
            finish(.failure(ScanError(code: "SCAN_FAILED", message: error.localizedDescription)))
            return
        }
        isPausing = false
        pending.append(data)
        phase = .busy(appearance.text("building", "Building the plan…"))
        Task { await finishMerged() }
    }
}
