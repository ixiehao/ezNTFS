import AppKit
import Combine
import Darwin
import EzNTFSCore
import Foundation
import OSLog
import Security
import ServiceManagement
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(setup: LaunchMode.current.isSetup)
    static let automaticallyMountsNewDisks: Bool = {
        #if EZNTFS_MONTEREY
        true
        #else
        false
        #endif
    }()
    private let logger = Logger(subsystem: "local.ezntfs.app", category: "mount")
    private static let checkingMountMessage: InterfaceMessage = "health.checkingMount"
    private static let mountNotReadyMessage: InterfaceMessage = "health.mountNotReady"
    enum Activity: Equatable { case mounting, ejecting, choosingCopy, copying, testingImage, verifying, checkingCopy }
    enum Preview: String {
        case ready, readOnly, copying, disconnected, dependencies, multiple, permissionDenied, mountRecovery, writeFailure
        case pendingRecovery, mountPointConflict, ejected
    }
    enum LoginStatus { case notRegistered, enabled, requiresApproval }

    @Published private(set) var disks: [ExternalVolume] = []
    @Published private(set) var selection: UInt64?
    @Published private(set) var remembered: Set<DiskFingerprint> = []
    @Published private var automaticMountExclusions: Set<DiskFingerprint> = []
    private var recognizedVolumes: Set<DiskFingerprint> = []
    @Published private(set) var ejectedDevices: Set<UInt64> = []
    @Published private(set) var activityVolume: UInt64?
    @Published private(set) var activity: Activity? {
        didSet {
            guard activity != oldValue else { return }
            operationRevision &+= 1
            if activity == nil && refreshPending { scheduleRefresh() }
        }
    }
    @Published private(set) var progress: CopyProgress?
    @Published private(set) var cancellationRequested = false
    @Published private(set) var receipt: CopyReceipt?
    @Published private(set) var message: InterfaceMessage?
    @Published private(set) var transferSize = TransferSize.large
    @Published private(set) var language = AppLanguage.system
    @Published private(set) var isError = false
    @Published private(set) var diagnostic: String?
    @Published private(set) var needsDiskPermission = false
    @Published private(set) var needsExtensionApproval = false
    @Published private(set) var mountRecovery: Mounting.RecoveryStatus?
    @Published private(set) var failedMountID: UInt64?
    @Published private(set) var failedEjectID: UInt64?
    @Published private(set) var verificationStage: String?
    @Published private(set) var autoMount = true
    @Published private(set) var loginStatus = LoginStatus.notRegistered

    @Published var dependencySheetPresented = false
    @Published var diskPermissionGuidePresented = false
    @Published private(set) var dependencyReport: DependencyReport?
    @Published private(set) var systemReport: SystemEnvironmentReport?
    @Published private(set) var checkingDependencies = false
    @Published private(set) var dependencyNotice: InterfaceMessage?
    @Published private(set) var preparingDependency = false
    @Published private(set) var needsMainInstall = false
    @Published private(set) var waitingForDiskPermission = false
    let setup: Bool
    var setupArchitectureMatches: Bool {
        if let previewArchitectureMatches { return previewArchitectureMatches }
        #if arch(x86_64)
        var translated: Int32 = 0
        var length = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &translated, &length, nil, 0) != 0 || translated != 1
        #else
        return true
        #endif
    }
    private var awaitingDependency: DependencyInstallStep?
    private var diskPermissionWatch: Task<Void, Never>?
    private var presentedInitialDiskPermission = false
    private var autoPresentedDiskPermission = false
    private struct PendingMount {
        let volume: ExternalVolume
        let transferSize: TransferSize
        let userInitiated: Bool
        var reason: MountWaitReason
    }
    @Published private var pendingMounts: [UInt64: PendingMount] = [:]
    private var approvalWatch: Task<Void, Never>?
    private enum ApprovalWatchKind: Equatable, Sendable { case extensionApproval, backgroundService }
    @Published private var approvalWatchKind: ApprovalWatchKind?
    var waitingForExtensionApproval: Bool { approvalWatchKind == .extensionApproval }
    var waitingForBackgroundService: Bool { approvalWatchKind == .backgroundService }
    private var queuedDependencyCheck: DependencyCheckRequest?
    private var downloadedFUSEInstaller: URL?
    private let resumeFUSEKey = "resumeAfterMacFUSE"

    private var operationRevision: UInt64 = 0
    private var refreshInProgress = false
    private var displayingScanError = false
    private var ejectNoticeDevice: UInt64?
    struct DriverWarning: Equatable {
        enum Scope: Hashable {
            case device(UInt64)
            case volume(UInt64)
        }

        let device: UInt64
        let scope: Scope
        let message: InterfaceMessage
        let detail: String
        var writeFailed: Bool { message.key == "error.ejectWrite" }
        var needsVerification: Bool { message.key == "error.pendingRecovery" }
        var titleKey: String { needsVerification ? "disk.recoveryPending" : "disk.attention" }
    }
    // Stay visible across scans, disconnects, and actions on other disks.
    @Published private(set) var driverWarnings: [DriverWarning] = []
    @Published private var pausedTargets: [DriverWarning.Scope: DriverWarning] = [:]
    @Published private var pendingMountConfirmations: [UInt64: TransferSize] = [:]
    @Published private var pendingRecoveryConfirmations: [UInt64: TransferSize] = [:]
    private var automaticMountPreflight = AutomaticMountPreflight()
    private var automaticMountRetry: Task<Void, Never>?
    private struct DisconnectedCheck {
        let volume: ExternalVolume
        let deadline: DispatchTime
        var warned = false
    }
    private var disconnectedChecks: [UInt64: DisconnectedCheck] = [:]
    private var disconnectedPoll: Task<Void, Never>?
    private var driverObserver: AnyCancellable?
    private var checkingDriver = false
    private var pendingChecks: [UInt64: ExternalVolume] = [:]
    private var diskEvents: DiskEvents?
    private var nigateExitObserver: AnyCancellable?
    private var activationObserver: AnyCancellable?
    private var installerExitObserver: AnyCancellable?
    private var scheduledRefresh: Task<Void, Never>?
    private var refreshPending = false
    private var sleeping = false
    private var disksBeforeSleep: [ExternalVolume] = []
    private let bootSession: String?
    private var sessionAttempts: Set<UInt64> = []
    private var receiptVolume: UInt64?
    private var copyWorker: Task<CopyReceipt, Error>?
    private var recoveryCancelRequested = false
    private let defaults = UserDefaults.standard
    private let preview: Bool
    private var previewHasInstalledApp: Bool?
    private var previewArchitectureMatches: Bool?
    #if EZNTFS_MONTEREY_PREVIEW
    private let testImage = PreviewTestImage()
    private let testImageBatchKey = "montereyTestImageBatch"
    @Published private(set) var testImageFingerprint: DiskFingerprint?
    private var testImageBatch: String?

    var attachedTestImage: ExternalVolume? {
        disks.first { $0.fingerprint == testImageFingerprint }
    }

    func isManagedTestImage(_ volume: ExternalVolume) -> Bool {
        volume.fingerprint == testImageFingerprint
    }

    func connectTestImage() {
        guard !preview, !sleeping, activity == nil else { return }
        guard !preparingDependency, awaitingDependency == nil, dependencyReport?.canMountReadWrite == true else {
            openDependencyHealth()
            return
        }
        guard let template = Bundle.main.url(forResource: "EZNTFS-QA.img", withExtension: "gz") else {
            setMessage("testImage.missing", error: true)
            return
        }
        activity = .testingImage
        setMessage("testImage.connecting")
        Task {
            do {
                let image = testImage
                let volume = try await Task.detached(priority: .userInitiated) {
                    try image.connect(template: template)
                }.value
                if testImageFingerprint != volume.fingerprint {
                    testImageBatch = nil
                    defaults.removeObject(forKey: testImageBatchKey)
                }
                testImageFingerprint = volume.fingerprint
                selection = volume.id
                setMessage(nil)
            } catch {
                setMessage("testImage.connectFailed", error: true, diagnostic: error.localizedDescription)
            }
            activity = nil
            await refresh()
        }
    }

    func verifyTestImage(_ volume: ExternalVolume) {
        guard !preview, activity == nil, isManagedTestImage(volume), volume.isWritable else { return }
        let previous = testImageBatch
        activity = .testingImage
        setMessage("testImage.verifying")
        Task {
            do {
                let image = testImage
                let result = try await Task.detached(priority: .userInitiated) {
                    if let previous {
                        try image.verifySample(in: previous, on: volume)
                        return previous
                    }
                    return try image.writeSample(to: volume)
                }.value
                testImageBatch = result
                defaults.set([volume.fingerprint.serial: result], forKey: testImageBatchKey)
                setMessage(previous == nil ? "testImage.writePassed" : "testImage.readPassed")
            } catch {
                setMessage("testImage.verifyFailed", error: true, diagnostic: error.localizedDescription)
                testImageBatch = nil
                defaults.removeObject(forKey: testImageBatchKey)
            }
            activity = nil
            await refresh()
        }
    }
    #endif

    private struct StoredEjections: Codable {
        let bootSession: String
        let connections: Set<UInt64>
    }

    private struct LegacyEjection: Decodable {
        let bootSession: String
        let usbConnection: UInt64
    }

    init(preview: Preview? = nil, setup: Bool = false, health: HealthScenario? = nil) {
        self.preview = preview != nil || health != nil
        self.setup = setup || (health?.opensInSetup ?? false)
        bootSession = preview == nil && health == nil && !setup ? Self.currentBootSession() : nil
        transferSize = TransferSize.load(from: defaults)
        language = defaults.string(forKey: "interfaceLanguage").flatMap(AppLanguage.init(rawValue:)) ?? .system
        if let preview {
            configurePreview(preview)
            return
        }
        if let health {
            configureHealthPreview(health)
            return
        }
        guard !setup else { return }
        remembered = RememberedDisks.load(defaults)
        if Self.automaticallyMountsNewDisks {
            automaticMountExclusions = RememberedDisks.loadExclusions(defaults)
            recognizedVolumes = RememberedDisks.loadRecognizedVolumes(defaults)
        }
        autoMount = defaults.object(forKey: "autoMount") as? Bool ?? true
        #if EZNTFS_MONTEREY_PREVIEW
        testImageFingerprint = testImage.fingerprint
        if let testImageFingerprint {
            testImageBatch = defaults.dictionary(forKey: testImageBatchKey)?[testImageFingerprint.serial] as? String
        }
        #endif
        restoreEjections()
    }

    private func configurePreview(_ preview: Preview) {
        let identity = DiskFingerprint(serial: "PREVIEW", vendor: 1, product: 1,
                                       partitionOffset: 1_048_576, partitionBytes: 1_000_000_000_000)
        remembered = [identity]
        if preview == .dependencies {
            let fuse = DependencyStatus.ready(path: "/example/macFUSE", version: "5.5.0")
            dependencyReport = DependencyReport(macFUSE: fuse,
                                                ntfs3g: .unavailable("Preview: driver verification failed."),
                                                service: .missing)
            systemReport = SystemEnvironmentReport(
                operatingSystem: .supported(current: "27.3", required: SystemRequirement.minimumMacOS.description),
                macFUSE: fuse,
                extensionApproval: .loaded(version: "5.5.0"),
                fullDiskAccess: .granted)
            dependencySheetPresented = true
            return
        }
        guard preview != .disconnected else { return }
        if preview == .ejected {
            ejectedDevices = [2]
            return
        }

        let path = "/Volumes/Demo Archive"
        let readOnly = preview == .readOnly || preview == .permissionDenied || preview == .mountRecovery
            || preview == .mountPointConflict
            || preview == .pendingRecovery
        let mount = VolumeMount(path: path, kind: readOnly ? "ntfs" : "macfuse",
                                readOnly: readOnly, availableCapacity: 640_000_000_000)
        disks = [ExternalVolume(connection: 1, deviceConnection: 2, fingerprint: identity, partition: "disk4s1",
                                wholeDisk: "disk4", name: "Demo Archive",
                                mount: mount, fileSystemConfirmed: true)]
        selection = 1
        if preview == .multiple || preview == .permissionDenied {
            let second = DiskFingerprint(serial: "PREVIEW-2", vendor: 1, product: 2,
                                         partitionOffset: 1_048_576, partitionBytes: 500_000_000_000)
            let writable = VolumeMount(path: "/Volumes/Demo Backup", kind: "macfuse", readOnly: false,
                                       availableCapacity: 248_000_000_000)
            disks.append(ExternalVolume(connection: 3, deviceConnection: 4, fingerprint: second, partition: "disk5s2",
                                        wholeDisk: "disk5", name: "Demo Backup",
                                        mount: preview == .permissionDenied ? writable : nil, fileSystemConfirmed: true))
            let third = DiskFingerprint(serial: "PREVIEW-3", vendor: 1, product: 3,
                                        partitionOffset: 1_048_576, partitionBytes: 2_000_000_000_000)
            let native = VolumeMount(path: "/Volumes/Demo Media",
                                     kind: preview == .permissionDenied ? "macfuse" : "ntfs",
                                     readOnly: preview != .permissionDenied, availableCapacity: 1_150_000_000_000)
            disks.append(ExternalVolume(connection: 5, deviceConnection: 6, fingerprint: third, partition: "disk6s2",
                                        wholeDisk: "disk6", name: "Demo Media", mount: native, fileSystemConfirmed: true))
        }
        if preview == .writeFailure {
            warnDriver(disks[0], detail: Disks.ejectWriteFailureMessage)
        }
        if preview == .pendingRecovery {
            warnDriver(disks[0], detail: Disks.pendingRecoveryMessage)
        }
        if preview == .ready {
            receiptVolume = 1
            receipt = CopyReceipt(destination: URL(fileURLWithPath: path + "/Example Copy"),
                                  files: 256, bytes: 4_214_656, writeSeconds: 18, verificationSeconds: 0.07)
        }
        if preview == .permissionDenied {
            showMountFailure("Error opening '/dev/disk4s1': Operation not permitted")
            failedMountID = selection
        }
        if preview == .mountRecovery {
            showMountFailure("\(Mounting.releasePendingMessage)\n\(Mounting.RecoveryStatus.readOnly.rawValue)")
            failedMountID = selection
        }
        if preview == .mountPointConflict {
            showMountFailure("Mount point error \(EEXIST) \(String(reflecting: path))\nFile exists\nMount point conflict: directory")
            failedMountID = selection
        }
        if preview == .copying {
            activity = .copying
            progress = CopyProgress(name: "Archive / Photo_0132.jpg", stage: .checking, filesCompleted: 131,
                                    fileCount: 256, bytesDone: 20, fileBytes: 35)
        }
    }

    /// Fills the model with a named environment state so previews and snapshots never touch the real system.
    private func configureHealthPreview(_ scenario: HealthScenario) {
        let fuse = DependencyStatus.ready(path: "/Library/Filesystems/macfuse.fs", version: "5.5.0")
        let ntfs = DependencyStatus.ready(path: "/usr/local/sbin/mount_ntfs", version: "2022.10.3")
        let service = DependencyStatus.ready(path: SystemDriver.serviceBundle.path, version: "0.5.13")
        let supported = OperatingSystemStatus.supported(current: "27.3",
                                                        required: SystemRequirement.minimumMacOS.description)
        func state(os: OperatingSystemStatus? = nil, fuse selectedFuse: DependencyStatus? = nil,
                   extensionStatus: MacFUSEExtensionStatus? = nil,
                   access: FullDiskAccessStatus? = nil) -> SystemEnvironmentReport {
            SystemEnvironmentReport(operatingSystem: os ?? supported, macFUSE: selectedFuse ?? fuse,
                                    extensionApproval: extensionStatus ?? .loaded(version: "5.5.0"),
                                    fullDiskAccess: access ?? .granted)
        }

        var report = DependencyReport(macFUSE: fuse, ntfs3g: ntfs, service: service)
        var environment: SystemEnvironmentReport? = state()
        var notice: InterfaceMessage?
        var checking = false
        var preparing = false
        var needsMain = false
        var installedApp = setup
        var architectureMatches = true

        switch scenario {
        case .ready:
            break
        case .firstInstall:
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            environment = state(fuse: .missing, extensionStatus: .notLoaded, access: .denied)
            installedApp = false
        case .installComponents:
            report = DependencyReport(macFUSE: fuse, ntfs3g: .missing, service: .missing)
            environment = state(extensionStatus: .notLoaded, access: .denied)
            installedApp = false
        case .upgrade:
            needsMain = true
            installedApp = true
        case .readyToOpen:
            installedApp = true
        case .extensionApproval:
            environment = state(extensionStatus: .awaitingApproval)
        case .extensionNotLoaded:
            environment = state(extensionStatus: .notLoaded)
        case .extensionUnknown:
            environment = state(extensionStatus: .unavailable("systemextensionsctl: registration state unavailable"))
        case .fullDiskAccess:
            environment = state(access: .denied)
        case .fullDiskAccessUnknown:
            environment = state(access: .unavailable("The mount service did not answer the access check."))
        case .driverRepair:
            report = DependencyReport(macFUSE: fuse, ntfs3g: .unavailable("NTFS-3G version mismatch: found 2022.5.1, required 2022.10.3."), service: service)
        case .serviceDisabled:
            report = DependencyReport(macFUSE: fuse, ntfs3g: ntfs, service: .disabled)
            environment = state(access: .denied)
        case .serviceUnavailable:
            report = DependencyReport(macFUSE: fuse, ntfs3g: ntfs, service: .unavailable("Service version 0.5.12 is older than required 0.5.13."))
        case .awaitingService:
            report = DependencyReport(macFUSE: fuse, ntfs3g: ntfs, service: .disabled)
            notice = "health.awaitingService"
            environment = state(access: .denied)
        case .downloading:
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            notice = "health.downloadingFuseTsinghua"
            preparing = true
            environment = state(fuse: .missing, extensionStatus: .notLoaded, access: .denied)
        case .awaitingFuse:
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            notice = "health.awaitingFuse"
            environment = state(fuse: .missing, extensionStatus: .notLoaded, access: .denied)
            installedApp = false
        case .awaitingInstaller:
            report = DependencyReport(macFUSE: fuse, ntfs3g: .missing, service: .missing)
            notice = "health.awaitingInstaller"
            environment = state(access: .denied)
            installedApp = false
        case .installIncomplete:
            report = DependencyReport(macFUSE: fuse, ntfs3g: .missing, service: .missing)
            notice = "health.installIncomplete"
            environment = state(access: .denied)
            installedApp = false
        case .diskBusy:
            // Matches the real path: Install was clicked while disks were in use, so nothing
            // has been installed yet and Retry Install is available once the disks are free.
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            notice = "health.repairBusy"
            environment = state(fuse: .missing, extensionStatus: .notLoaded, access: .denied)
        case .downloadError:
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            notice = "health.downloadError"
            environment = state(fuse: .missing, extensionStatus: .notLoaded, access: .denied)
        case .mainInstallerMissing:
            report = DependencyReport(macFUSE: fuse, ntfs3g: .missing, service: .missing)
            notice = "health.mainInstallerMissing"
            environment = state(access: .denied)
        case .osUnsupported:
            environment = state(os: .unsupported(current: "12.6",
                                                  required: SystemRequirement.minimumMacOS.description))
        case .wrongArchitecture:
            notice = "setup.wrongArchitecture"
            architectureMatches = false
            installedApp = false
        case .checking:
            report = DependencyReport(macFUSE: .missing, ntfs3g: .missing, service: .missing)
            environment = nil
            checking = true
            installedApp = false
        }

        dependencyReport = scenario == .checking ? nil : report
        systemReport = environment
        dependencyNotice = notice
        checkingDependencies = checking
        preparingDependency = preparing
        needsMainInstall = needsMain
        previewHasInstalledApp = installedApp
        previewArchitectureMatches = architectureMatches
        activity = nil
        dependencySheetPresented = !setup
    }

    var selected: ExternalVolume? { disks.first { $0.id == selection } }
    var waitingToDisconnect: Bool { disks.isEmpty && driverWarnings.isEmpty && pausedTargets.isEmpty && !ejectedDevices.isEmpty }

    var visibleReceipt: CopyReceipt? {
        guard let selected, !isPaused(selected), selected.connection == receiptVolume, let receipt, let mount = selected.mount,
              receipt.destination.path.hasPrefix(mount.path + "/") else { return nil }
        return receipt
    }

    func diskLabel(_ disk: ExternalVolume) -> String {
        disks.lazy.filter { $0.name == disk.name }.dropFirst().isEmpty
            ? disk.name : "\(disk.name) · \(disk.partition)"
    }

    func select(_ id: UInt64) {
        guard activity == nil, disks.contains(where: { $0.id == id }), selection != id else { return }
        selection = id
        if pendingMountConfirmations[id] != nil {
            showMountConfirmationTimeout(for: id)
        } else if !needsDiskPermission, !needsExtensionApproval, let disk = selected,
                  let detail = automaticMountPreflight.failureDetail(for: disk), !isPaused(disk) {
            showAutomaticMountFailure(disk, detail: detail)
        } else if !needsDiskPermission {
            setMessage(nil)
        }
    }

    func startMonitoring() {
        guard !preview, diskEvents == nil else { return }
        if nigateExitObserver == nil {
            nigateExitObserver = NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.didTerminateApplicationNotification)
                .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
                .filter { $0.bundleIdentifier == "io.hoochanlon.github" }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    MainActor.assumeIsolated { self?.scheduleRefresh() }
                }
        }
        observeDependencyReturn()
        // Untrusted notification. Ignore its payload; query only the signed
        // service for identities we already know. Never trigger a disk scan.
        driverObserver = DistributedNotificationCenter.default()
            .publisher(for: Notification.Name("local.ezntfs.driverAttention"))
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.checkDriverStatus(self.disks.filter {
                        $0.mount?.kind == "macfuse" || self.isMountConfirmationPending($0)
                    } + self.disconnectedChecks.values.map(\.volume))
                }
            }
        diskEvents = DiskEvents(onChange: { [weak self] in self?.scheduleRefresh() },
                                onSleep: { [weak self] in self?.prepareForSleep() },
                                onWake: { [weak self] in self?.refreshAfterWake() })
        if diskEvents == nil {
            logger.error("Could not subscribe to macOS disk events.")
            setMessage("error.diskEvents", error: true)
        }
        scheduleRefresh()
        Task { await checkDependencies() }
    }

    private func scheduleRefresh() {
        guard scheduledRefresh == nil else { return }
        scheduledRefresh = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self else { return }
            scheduledRefresh = nil
            await refresh()
        }
    }

    private func prepareForSleep() {
        guard !sleeping else { return }
        sleeping = true
        resetAutomaticMountPreflight()
        disksBeforeSleep = disks
        operationRevision &+= 1
    }

    private func refreshAfterWake() {
        sessionAttempts = Disks.mountAttemptsAfterWake(sessionAttempts, disksBeforeSleep: disksBeforeSleep)
        disksBeforeSleep.removeAll()
        sleeping = false
        scheduleRefresh()
    }

    func refresh() async {
        guard !preview else { return }
        guard !sleeping, !refreshInProgress, activity == nil else {
            refreshPending = true
            return
        }
        refreshPending = false
        let currentLoginStatus = Self.readLoginStatus()
        if loginStatus != currentLoginStatus { loginStatus = currentLoginStatus }

        let connectedEjections = ejectedDevices.filter { Disks.isDeviceConnected($0) }
        if connectedEjections != ejectedDevices {
            saveEjections(connectedEjections)
            if let ejectNoticeDevice, !connectedEjections.contains(ejectNoticeDevice) { setMessage(nil) }
        }

        refreshInProgress = true
        defer {
            refreshInProgress = false
            if refreshPending && activity == nil && !sleeping { scheduleRefresh() }
        }
        let excluded = ejectedDevices
        let prior = remembered.union(recognizedVolumes).union(disks.map(\.fingerprint))
        #if EZNTFS_MONTEREY_PREVIEW
        let known = prior.union([testImageFingerprint].compactMap { $0 })
        #else
        let known = prior
        #endif
        let revision = operationRevision
        let result = await Task.detached(priority: .utility) {
            Result { try Disks.scan(known: known, excluding: excluded) }
        }.value
        guard !sleeping, activity == nil, operationRevision == revision, ejectedDevices == excluded else {
            refreshPending = true
            return
        }

        switch result {
        case let .success(inventory):
            // Probe once on arrival and on driver events. Previous macFUSE
            // volumes also need a status check when their device disappears.
            let knownConnections = Set(disks.map(\.connection))
            let previouslyManaged = Set(disks.filter { $0.mount?.kind == "macfuse" || isMountConfirmationPending($0) }.map(\.id))
            let connected = Set(inventory.map(\.connection))
            for id in connected { disconnectedChecks.removeValue(forKey: id) }
            trackMissingManagedVolumes(connected: connected)
            let (autoCandidates, waitingAutomatic) = automaticMountTargets(in: inventory)
            let preflightTargets = canCheckAutomaticMount ? autoCandidates + waitingAutomatic : []
            automaticMountPreflight.updateCandidates(preflightTargets)
            let now = DispatchTime.now()
            checkDriverStatus(disconnectedChecks.values.filter { !$0.warned }.map(\.volume)
                + inventory.filter {
                    !knownConnections.contains($0.connection) || $0.mount?.kind == "macfuse"
                        || previouslyManaged.contains($0.id) || isMountConfirmationPending($0)
                } + preflightTargets.filter { automaticMountPreflight.shouldCheck($0, now: now) })
            if disks != inventory { disks = inventory }
            if selected == nil { selection = disks.first?.id }
            if displayingScanError { setMessage(nil) }
            if let failedMountID {
                if let target = inventory.first(where: { $0.id == failedMountID }) {
                    if !target.isWritable, let recovery = mountRecovery, recovery != .unconfirmed {
                        let kind = recovery == .driverReadOnly ? "macfuse" : "ntfs"
                        if target.mount?.kind != kind || target.mount?.readOnly != true {
                            mountRecovery = nil
                        }
                    }
                } else {
                    setMessage(nil)
                }
            }
            let waitingMounts = pendingMounts.values.sorted {
                if $0.userInitiated != $1.userInitiated { return $0.userInitiated }
                return $0.volume.id < $1.volume.id
            }
            for pending in waitingMounts {
                let target = Disks.permissionRetryTarget(pending.volume, in: inventory,
                    automaticPolicy: pending.userInitiated ? nil : automaticMountPolicy)
                guard let target, !isPaused(target), pending.userInitiated || autoMount else {
                    pendingMounts.removeValue(forKey: pending.volume.id)
                    continue
                }
                if !preparingDependency, awaitingDependency == nil,
                   (pending.userInitiated || automaticMountPreflight.isVerified(target)),
                   pending.reason.canResume(dependencies: dependencyReport, environment: systemReport,
                                            competingAppRunning: competingAppRunning) {
                    pendingMounts.removeValue(forKey: target.id)
                    startMount(target, userInitiated: pending.userInitiated, requestedSize: pending.transferSize)
                    return
                }
            }
            // Do not bypass a known blocker by attempting other automatic mounts.
            // An exhausted preflight with a resolved prerequisite is no longer a waiting mount.
            let blocked = pendingMounts.values.contains { pending in
                let target = inventory.first { $0.id == pending.volume.id } ?? pending.volume
                return pending.reason.isConfirmed && (pending.userInitiated
                    || automaticMountPreflight.failureDetail(for: target) == nil
                    || !pending.reason.canResume(dependencies: dependencyReport, environment: systemReport,
                                                 competingAppRunning: competingAppRunning))
            }
            if !blocked, let target = autoCandidates.first(where: {
                automaticMountPreflight.isVerified($0) || dependencyReport?.canMountReadWrite == false
            }) {
                startMount(target)
                return
            }
            if !needsDiskPermission, !needsExtensionApproval, let failure = automaticMountPreflight.takeFailure() {
                showAutomaticMountFailure(failure.volume, detail: failure.detail)
            }
        case let .failure(error):
            // A failed scan must not discard the only identity available for
            // checking a late driver exit or write error.
            trackMissingManagedVolumes(connected: [])
            resetAutomaticMountPreflight()
            checkDriverStatus(disconnectedChecks.values.filter { !$0.warned }.map(\.volume))
            disks = []
            selection = nil
            if !displayingScanError || diagnostic != error.localizedDescription {
                logger.error("Disk status refresh failed: \(error.localizedDescription, privacy: .public)")
            }
            setMessage("error.refresh", error: true, diagnostic: error.localizedDescription)
            displayingScanError = true
        }
    }

    private func trackMissingManagedVolumes(connected: Set<UInt64>) {
        for disk in disks where !connected.contains(disk.id) &&
            (disk.mount?.kind == "macfuse" || isMountConfirmationPending(disk) || pendingRecoveryConfirmations[disk.id] != nil) {
            if disconnectedChecks[disk.id] == nil, !ejectedDevices.contains(disk.deviceConnection) {
                disconnectedChecks[disk.id] = DisconnectedCheck(volume: disk, deadline: .now() + .seconds(15))
            }
        }
    }

    private func restoreEjections() {
        guard let bootSession else { return }
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: "ejectedDevices"),
           let saved = try? decoder.decode(StoredEjections.self, from: data), saved.bootSession == bootSession {
            ejectedDevices = saved.connections.filter { Disks.isDeviceConnected($0) }
        } else if defaults.data(forKey: "ejectedDevices") == nil,
                  let data = defaults.data(forKey: "ejectedUSB"),
                  let saved = try? decoder.decode(LegacyEjection.self, from: data),
                  saved.bootSession == bootSession, Disks.isDeviceConnected(saved.usbConnection) {
            saveEjections([saved.usbConnection])
        }
    }

    private func saveEjections(_ connections: Set<UInt64>) {
        ejectedDevices = connections
        if let bootSession,
           let data = try? JSONEncoder().encode(StoredEjections(bootSession: bootSession, connections: connections)) {
            defaults.set(data, forKey: "ejectedDevices")
        }
    }

    private static func currentBootSession() -> String? {
        var bytes = [CChar](repeating: 0, count: 64)
        var count = bytes.count
        let result = bytes.withUnsafeMutableBufferPointer {
            sysctlbyname("kern.bootsessionuuid", $0.baseAddress, &count, nil, 0)
        }
        guard result == 0 else { return nil }
        return UUID(uuidString: String(decoding: bytes.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self))?
            .uuidString
    }

    func automaticMountRestriction(for disk: ExternalVolume) -> String? {
        if !Self.automaticallyMountsNewDisks && !disk.fingerprint.canRemember { return language.text("error.noIdentity") }
        if disks.contains(where: { $0.id != disk.id && $0.fingerprint == disk.fingerprint }) {
            return language.text("error.duplicateIdentity")
        }
        if !autoMount { return language.text("error.autoMountOff") }
        return nil
    }

    private var automaticMountPolicy: AutomaticMountPolicy {
        Self.automaticallyMountsNewDisks ? .connectedExcept(automaticMountExclusions) : .remembered(remembered)
    }

    private var canCheckAutomaticMount: Bool {
        !sleeping && dependencyReport?.canMountReadWrite == true && !preparingDependency && awaitingDependency == nil
    }

    private func automaticMountTargets(in inventory: [ExternalVolume]) -> (new: [ExternalVolume], waiting: [ExternalVolume]) {
        guard autoMount else { return ([], []) }
        let candidates = Disks.automaticCandidates(inventory, policy: automaticMountPolicy,
            attempted: sessionAttempts.union(pendingMounts.keys)).filter { !isPaused($0) }
        let waiting = pendingMounts.values.filter { !$0.userInitiated }.compactMap {
            Disks.permissionRetryTarget($0.volume, in: inventory, automaticPolicy: automaticMountPolicy)
        }.filter { !isPaused($0) }
        return (candidates, waiting)
    }

    private func currentAutomaticMountTarget(_ requested: ExternalVolume) -> ExternalVolume? {
        guard canCheckAutomaticMount, !ejectedDevices.contains(requested.deviceConnection),
              Disks.isMediaConnected(requested.id) else { return nil }
        let targets = automaticMountTargets(in: disks)
        return Disks.permissionRetryTarget(requested, in: targets.new + targets.waiting)
    }

    private func resetAutomaticMountPreflight() {
        automaticMountPreflight.removeAll()
        automaticMountRetry?.cancel()
        automaticMountRetry = nil
    }

    private func scheduleAutomaticMountRetry() {
        automaticMountRetry?.cancel()
        automaticMountRetry = nil
        guard canCheckAutomaticMount, let deadline = automaticMountPreflight.nextRetry else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        let delay = deadline.uptimeNanoseconds > now ? deadline.uptimeNanoseconds - now : 0
        automaticMountRetry = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            automaticMountRetry = nil
            scheduleRefresh()
        }
    }

    func automaticMountEnabled(for disk: ExternalVolume) -> Bool {
        automaticMountPolicy.includes(disk.fingerprint)
    }

    func setDiskAutomaticMount(_ enabled: Bool, diskID: UInt64) {
        guard !preview, activity == nil, let disk = disks.first(where: { $0.id == diskID }),
              automaticMountRestriction(for: disk) == nil else { return }
        do {
            if Self.automaticallyMountsNewDisks {
                var exclusions = automaticMountExclusions
                if enabled { exclusions.remove(disk.fingerprint) }
                else { exclusions.insert(disk.fingerprint) }
                try RememberedDisks.saveExclusions(exclusions, to: defaults)
                automaticMountExclusions = exclusions
            } else {
                var updated = remembered
                if enabled { updated.insert(disk.fingerprint) }
                else { updated.remove(disk.fingerprint) }
                try RememberedDisks.save(updated, to: defaults)
                remembered = updated
            }
            setMessage(InterfaceMessage(enabled ? "notice.autoMountOn" : "notice.autoMountOff",
                               arguments: [disk.name]))
            automaticMountPreflight.remove(disk.id)
            if enabled {
                sessionAttempts.remove(disk.connection)
                scheduleRefresh()
            } else if pendingMounts[disk.id]?.userInitiated == false {
                pendingMounts.removeValue(forKey: disk.id)
            }
        } catch {
            setMessage("error.saveAutoMount", error: true, diagnostic: error.localizedDescription)
        }
    }

    func setTransferSize(_ size: TransferSize) {
        guard activity == nil else { return }
        transferSize = size
        if !preview { size.save(to: defaults) }
    }

    func setLanguage(_ language: AppLanguage) {
        self.language = language
        if !preview { defaults.set(language.rawValue, forKey: "interfaceLanguage") }
    }

    func setAutomatic(_ enabled: Bool) {
        guard !preview else { return }
        autoMount = enabled
        resetAutomaticMountPreflight()
        defaults.set(enabled, forKey: "autoMount")
        if enabled {
            sessionAttempts = []
            scheduleRefresh()
        } else {
            pendingMounts = pendingMounts.filter { $0.value.userInitiated }
        }
    }

    func setLogin(_ enabled: Bool) {
        guard !preview, #available(macOS 13.0, *) else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginStatus = Self.readLoginStatus()
            if loginStatus == .requiresApproval {
                setMessage("settings.loginHint")
                if enabled { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            setMessage("error.login", error: true, diagnostic: error.localizedDescription)
        }
    }

    private static func readLoginStatus() -> LoginStatus {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled: return .enabled
            case .requiresApproval: return .requiresApproval
            default: break
            }
        }
        return .notRegistered
    }

    func openLegacyLoginItems() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preferences.users") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLoginItems() {
        if #available(macOS 13.0, *) { SMAppService.openSystemSettingsLoginItems() }
        else { openLegacyLoginItems() }
    }

    func openDependencyHealth() {
        dependencySheetPresented = true
        Task { await checkDependencies() }
    }

    var dependencyStep: DependencyInstallStep? {
        let step = dependencyReport?.installStep(needsMainInstall: needsMainInstall)
        #if EZNTFS_MONTEREY || EZNTFS_MONTEREY_PREVIEW
        if #unavailable(macOS 13.0), step == .serviceSettings { return .mainInstaller }
        #endif
        return step
    }

    func startSetup() {
        guard setupArchitectureMatches else {
            dependencyNotice = "setup.wrongArchitecture"
            return
        }
        observeDependencyReturn()
        if defaults.bool(forKey: resumeFUSEKey) { awaitingDependency = .macFUSE }
        Task { await checkDependencies() }
    }

    private func observeDependencyReturn() {
        activationObserver = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if !self.setup { self.loginStatus = Self.readLoginStatus() }
                    guard self.setup || self.dependencySheetPresented || self.awaitingDependency != nil
                            || self.dependencyReport?.canMountReadWrite != true || self.needsDiskPermission
                            || self.needsExtensionApproval || self.systemReport?.fullDiskAccess == .denied
                            || !self.pendingMounts.isEmpty || self.approvalWatchKind != nil else { return }
                    await self.checkDependencies()
                }
            }
        installerExitObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .filter { $0.bundleIdentifier == "com.apple.installer" }
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.installer")
                        .allSatisfy(\.isTerminated) else { return }
                    if self.awaitingDependency == .macFUSE { self.removeDownloadedInstaller() }
                    let packageClosed = self.awaitingDependency != nil && self.awaitingDependency != .serviceSettings
                    guard self.setup || packageClosed else { return }
                    await self.checkDependencies(installerClosed: packageClosed)
                }
            }
    }

    func checkDependencies(startInstall: Bool = false, installerClosed: Bool = false) async {
        guard !preview, !setup || setupArchitectureMatches,
              !startInstall || activity == nil else { return }
        if checkingDependencies || preparingDependency {
            var queued = queuedDependencyCheck ?? DependencyCheckRequest()
            queued.merge(startInstall: startInstall, closedInstallerStep: installerClosed ? awaitingDependency : nil)
            queuedDependencyCheck = queued
            return
        }
        checkingDependencies = true
        defer {
            checkingDependencies = false
            if let queued = queuedDependencyCheck {
                queuedDependencyCheck = nil
                let closed = queued.installerClosed(for: awaitingDependency)
                Task { await checkDependencies(startInstall: queued.startInstall, installerClosed: closed) }
            }
        }
        if startInstall { dependencyNotice = nil }
        let fromSetup = setup
        let targetBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let (report, requiresMain, environment) = await Task.detached(priority: .utility) {
            let report = Dependencies.inspect(fromSetup: fromSetup)
            let requiresMain = fromSetup && Dependencies.needsInstallation(build: targetBuild)
            // The setup bundle has a different signing identity from the installed
            // client. Let the installed app perform the authenticated access check.
            let environment = SystemEnvironment.inspect(macFUSE: report.macFUSE, accessProbe: {
                fromSetup ? .unavailable("Permission check runs in the installed application.")
                    : MountServiceClient.fullDiskAccess()
            })
            return (report, requiresMain, environment)
        }.value
        // A newly available service or grant is a fresh opportunity, even if
        // the previous connection exhausted its status checks.
        if !report.canMountReadWrite || dependencyReport?.canMountReadWrite != true
            || (systemReport?.fullDiskAccess != .granted && environment.fullDiskAccess == .granted) {
            resetAutomaticMountPreflight()
        }
        if case .loaded = environment.extensionApproval, systemReport?.extensionApproval != environment.extensionApproval {
            resetAutomaticMountPreflight()
        }
        dependencyReport = report
        systemReport = environment
        updatePendingMountReasons(access: environment.fullDiskAccess, extensionStatus: environment.extensionApproval)
        needsMainInstall = requiresMain
        if installerClosed, NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.installer")
                .allSatisfy(\.isTerminated), awaitingDependency != nil, dependencyStep != nil,
           !completedDependencyStep(report) {
            awaitingDependency = nil
            dependencyNotice = "health.installIncomplete"
        }
        if startInstall || dependencyStep == nil || completedDependencyStep(report) {
            if setup { defaults.removeObject(forKey: resumeFUSEKey) }
            let continuing = startInstall || awaitingDependency != nil
            awaitingDependency = nil
            if let step = dependencyStep, continuing {
                await openDependencyInstaller(for: step)
            } else if dependencyStep == nil {
                dependencyNotice = nil
            }
        }
        if approvalWatchKind == .backgroundService, report.service.path != nil {
            stopApprovalWatch()
        } else if approvalWatchKind == .extensionApproval, case .loaded = environment.extensionApproval {
            stopApprovalWatch()
        }
        if setup {
            if dependencyStep == nil, environment.operatingSystem.isSupported, hasInstalledApp,
               !FileManager.default.fileExists(atPath: SystemDriver.support.appendingPathComponent(".installing").path) {
                openInstalledApp()
            }
            return
        }
        if environment.fullDiskAccess == .denied, report.canMountReadWrite, !presentedInitialDiskPermission {
            presentedInitialDiskPermission = true
            if !dependencySheetPresented, environment.extensionApproval != .awaitingApproval, !needsExtensionApproval {
                diskPermissionGuidePresented = true
            } else {
                autoPresentedDiskPermission = !dependencySheetPresented
                dependencySheetPresented = true
            }
        } else if environment.fullDiskAccess == .granted, report.service.path != nil {
            waitingForDiskPermission = false
            diskPermissionWatch?.cancel()
            diskPermissionWatch = nil
            if autoPresentedDiskPermission, report.canMountReadWrite, case .loaded = environment.extensionApproval {
                dependencySheetPresented = false
                autoPresentedDiskPermission = false
            }
        }
        if message == Self.checkingMountMessage || message == Self.mountNotReadyMessage {
            let ready = dependencyReport?.canMountReadWrite == true
            setMessage(ready ? nil : Self.mountNotReadyMessage, error: !ready)
        }
        await refresh()
    }

    func installDependency() {
        Task { await checkDependencies(startInstall: true) }
    }

    private func completedDependencyStep(_ report: DependencyReport) -> Bool {
        switch awaitingDependency {
        case .macFUSE: report.macFUSE.path != nil
        case .mainInstaller: !needsMainInstall && report.ntfs3g.path != nil && report.service == .disabled
        case .driverRepair: report.ntfs3g.path != nil
        case .serviceSettings: report.service.path != nil
        case nil: false
        }
    }

    private func openDependencyInstaller(for step: DependencyInstallStep) async {
        guard activity == nil else {
            dependencyNotice = "health.repairBusy"
            return
        }
        if step == .serviceSettings, #available(macOS 13.0, *) {
            awaitingDependency = step
            dependencyNotice = "health.awaitingService"
            SMAppService.openSystemSettingsLoginItems()
            watchApproval(.backgroundService)
            return
        }
        preparingDependency = true
        defer { preparingDependency = false }
        guard await disksAllowInstallation() else { return }

        do {
            let installer: URL
            switch step {
            case .macFUSE:
                if downloadedFUSEInstaller == nil {
                    let report: @Sendable (MacFUSEInstaller.Source) async -> Void = { [weak self] source in
                        await self?.showFUSEDownload(source)
                    }
                    downloadedFUSEInstaller = try await Task.detached(priority: .userInitiated) {
                        try await MacFUSEInstaller.prepare(reporting: report)
                    }.value
                }
                guard let downloadedFUSEInstaller else { return }
                installer = downloadedFUSEInstaller
                guard await disksAllowInstallation() else {
                    removeDownloadedInstaller()
                    return
                }
            case .mainInstaller:
                if setup {
                    installer = try bundledInstaller("ezNTFS-Install")
                    guard await closeInstalledAppForUpgrade(), await disksAllowInstallation() else { return }
                } else {
                    guard FileManager.default.fileExists(atPath: Dependencies.cachedInstaller.path) else {
                        dependencyNotice = "health.mainInstallerMissing"
                        return
                    }
                    try SystemDriver.protectedPath(Dependencies.cachedInstaller)
                    installer = Dependencies.cachedInstaller
                }
            case .driverRepair:
                installer = try bundledInstaller("ezNTFS-Driver")
            case .serviceSettings:
                return
            }
            guard NSWorkspace.shared.open(installer) else {
                if step == .macFUSE { removeDownloadedInstaller() }
                dependencyNotice = "health.installerError"
                return
            }
            awaitingDependency = step
            if setup && step == .macFUSE { defaults.set(true, forKey: resumeFUSEKey) }
            dependencyNotice = step == .macFUSE ? "health.awaitingFuse" : "health.awaitingInstaller"
        } catch MacFUSEInstaller.PreparationError.download {
            dependencyNotice = "health.downloadError"
        } catch {
            dependencyNotice = step == .macFUSE ? "health.verifyError" : "health.installerError"
            logger.error("Dependency installer preparation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func disksAllowInstallation() async -> Bool {
        let usage = await Task.detached(priority: .utility) { Dependencies.installationUsage() }.value
        dependencyNotice = activity == nil ? usage.repairBlockMessage : "health.repairBusy"
        return dependencyNotice == nil
    }

    private func bundledInstaller(_ name: String) throws -> URL {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess,
              let url = Bundle.main.url(forResource: name, withExtension: "pkg") else {
            throw EZError("Installer bundle verification failed.")
        }
        return url
    }

    private func removeDownloadedInstaller() {
        guard let downloadedFUSEInstaller else { return }
        try? FileManager.default.removeItem(at: downloadedFUSEInstaller.deletingLastPathComponent())
        self.downloadedFUSEInstaller = nil
    }

    private func showFUSEDownload(_ source: MacFUSEInstaller.Source) {
        dependencyNotice = switch source {
        case .official: "health.downloadingFuse"
        case .tsinghua: "health.downloadingFuseTsinghua"
        case .nanjing: "health.downloadingFuseNanjing"
        }
    }

    var hasInstalledApp: Bool {
        if let previewHasInstalledApp { return previewHasInstalledApp }
        return setup && Bundle(url: Dependencies.installedApp) != nil
    }

    func openInstalledApp(closeSetup: Bool = true) {
        if NSWorkspace.shared.open(Dependencies.installedApp), closeSetup { NSApp.terminate(nil) }
    }

    private func closeInstalledAppForUpgrade() async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "local.ezntfs.app").filter {
            $0.bundleURL?.standardizedFileURL.path == Dependencies.installedApp.standardizedFileURL.path && !$0.isTerminated
        }
        guard !running.isEmpty else { return true }
        running.forEach { _ = $0.terminate() }
        let deadline = DispatchTime.now() + .seconds(4)
        while DispatchTime.now() < deadline {
            if running.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        dependencyNotice = "health.quitToInstall"
        return false
    }

    func startMount() {
        guard let selected else { return }
        startMount(selected, userInitiated: true)
    }

    func startMount(diskID: UInt64) {
        guard activity == nil, let target = disks.first(where: { $0.id == diskID }) else { return }
        select(diskID)
        startMount(target, userInitiated: true)
    }

    private var competingAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "io.hoochanlon.github").isEmpty
    }

    private func deferMount(_ target: ExternalVolume, transferSize: TransferSize,
                            userInitiated: Bool, reason: MountWaitReason) {
        pendingMounts[target.id] = PendingMount(volume: target, transferSize: transferSize,
                                               userInitiated: userInitiated, reason: reason)
    }

    func isWaitingForMount(_ volume: ExternalVolume) -> Bool {
        guard let pending = pendingMounts[volume.id] else { return false }
        return pending.reason.isConfirmed && (pending.userInitiated || automaticMountPreflight.failureDetail(for: volume) == nil)
    }

    private func updatePendingMountReasons(access: FullDiskAccessStatus, extensionStatus: MacFUSEExtensionStatus? = nil) {
        for (id, pending) in pendingMounts where !pending.reason.isConfirmed {
            let reason = pending.reason.afterAccessCheck(access).flatMap { reason in
                if let extensionStatus { return reason.afterExtensionCheck(extensionStatus) }
                return reason
            }
            if let reason {
                pendingMounts[id]?.reason = reason
            } else {
                pendingMounts.removeValue(forKey: id)
            }
        }
    }

    private func startMount(_ target: ExternalVolume, userInitiated: Bool = false, requestedSize: TransferSize? = nil) {
        guard !preview, activity == nil, !sleeping, target.canMountReadWrite else { return }
        guard !isPaused(target) else { return }
        if userInitiated { automaticMountPreflight.remove(target.id) }
        let transferSize = requestedSize ?? self.transferSize
        guard let report = dependencyReport, !preparingDependency, awaitingDependency == nil else {
            deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .components)
            if userInitiated { setMessage(Self.checkingMountMessage) }
            return
        }
        guard report.canMountReadWrite else {
            deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .components)
            setMessage(Self.mountNotReadyMessage, error: true)
            if userInitiated { openDependencyHealth() }
            return
        }
        if systemReport?.fullDiskAccess == .denied {
            deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .diskAccess)
            setMessage("error.permission", error: true, needsDiskPermission: true)
            failedMountID = target.id
            if userInitiated && !dependencySheetPresented { diskPermissionGuidePresented = true }
            return
        }
        if systemReport?.extensionApproval == .awaitingApproval {
            deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .extensionApproval)
            setMessage("error.extensionApproval", error: true, needsExtensionApproval: true)
            failedMountID = target.id
            return
        }
        if competingAppRunning {
            deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .competingApp)
            setMessage("error.nigate", error: true)
            return
        }
        pendingMounts.removeValue(forKey: target.id)
        automaticMountPreflight.remove(target.id)
        sessionAttempts.insert(target.connection)
        runMount(target, transferSize: transferSize, userInitiated: userInitiated)
    }

    private func runMount(_ target: ExternalVolume, transferSize: TransferSize, confirmOnly: Bool = false,
                          userInitiated: Bool = true) {
        activityVolume = target.id
        activity = .mounting
        setMessage(InterfaceMessage(confirmOnly ? "notice.mountConfirmationRetrying" : "notice.mounting",
                                    arguments: [target.name]))
        Task {
            do {
                if confirmOnly {
                    try await retryMountConfirmation(target, transferSize: transferSize)
                } else {
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            try MountServiceClient.mount(target, transferSize: transferSize)
                        }.value
                    } catch let error as EZError where error.message == Mounting.confirmationPendingMessage {
                        pendingMountConfirmations[target.id] = transferSize
                        setMessage(InterfaceMessage("notice.mountConfirmationRetrying", arguments: [target.name]))
                        try await retryMountConfirmation(target, transferSize: transferSize)
                    }
                }
                mountConfirmed(target, showNotice: true)
            } catch {
                mountFailed(target, detail: error.localizedDescription)
                if needsDiskPermission, !confirmOnly {
                    deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .unconfirmedDiskAccess)
                } else if needsExtensionApproval, !confirmOnly {
                    deferMount(target, transferSize: transferSize, userInitiated: userInitiated, reason: .unconfirmedExtensionApproval)
                }
            }
            activityVolume = nil
            activity = nil
            if needsDiskPermission || needsExtensionApproval { await checkDependencies() }
            await refresh()
        }
    }

    private func retryMountConfirmation(_ target: ExternalVolume, transferSize: TransferSize) async throws {
        for delay: UInt64 in [250_000_000, 750_000_000, 1_500_000_000] {
            try await Task.sleep(nanoseconds: delay)
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try MountServiceClient.confirmReadWrite(target, transferSize: transferSize)
                }.value
                return
            } catch let error as EZError where error.message == Mounting.confirmationPendingMessage {
                continue
            }
        }
        throw EZError(Mounting.confirmationPendingMessage)
    }

    private func mountConfirmed(_ target: ExternalVolume, showNotice: Bool) {
        pendingMountConfirmations.removeValue(forKey: target.id)
        guard !isPaused(target) else { return }
        if Self.automaticallyMountsNewDisks, target.fingerprint.canRemember,
           recognizedVolumes.insert(target.fingerprint).inserted {
            try? RememberedDisks.saveRecognizedVolumes(recognizedVolumes, to: defaults)
        }
        logger.notice("Read-write mount confirmed.")
        if showNotice { setMessage(InterfaceMessage("notice.mounted", arguments: [target.name])) }
    }

    private func mountFailed(_ target: ExternalVolume, detail: String) {
        logger.error("Read-write mount failed: \(detail, privacy: .public)")
        if driverIssueKey(detail) != nil {
            pendingMountConfirmations.removeValue(forKey: target.id)
            warnDriver(target, detail: detail)
        } else if detail == Mounting.confirmationPendingMessage {
            showMountConfirmationTimeout(for: target.id)
        } else {
            if detail == Mounting.confirmationEndedMessage || detail.hasPrefix(Mounting.driverReadOnlyMessage) {
                pendingMountConfirmations.removeValue(forKey: target.id)
            }
            showMountFailure(detail)
            failedMountID = target.id
        }
    }

    private func showAutomaticMountFailure(_ disk: ExternalVolume, detail: String) {
        setMessage(InterfaceMessage("error.autoMountStatus", arguments: [disk.name]), error: true, diagnostic: detail)
        failedMountID = disk.id
    }

    private func showMountConfirmationTimeout(for id: UInt64) {
        setMessage("error.mountConfirmationPending", error: true)
        failedMountID = id
    }

    func isMountConfirmationPending(_ volume: ExternalVolume) -> Bool {
        pendingMountConfirmations[volume.id] != nil
    }

    func isConfirmingMountOnDevice(_ volume: ExternalVolume) -> Bool {
        disks.contains { $0.deviceConnection == volume.deviceConnection && isMountConfirmationPending($0) }
    }

    func isPaused(_ volume: ExternalVolume) -> Bool {
        pausedTargets[.device(volume.deviceConnection)] != nil || needsRecoveryVerification(volume)
            || isMountConfirmationPending(volume)
    }

    func needsRecoveryVerification(_ volume: ExternalVolume) -> Bool {
        pausedTargets[.volume(volume.connection)]?.needsVerification == true
    }

    /// Whether the disk card may offer "Verify & restore read-write". The
    /// volume must be in the pending-recovery state, natively read-only, and
    /// no other operation may be in flight. Finder access stays available via
    /// the separate "Open in Finder" button.
    func canVerifyAndRecover(_ volume: ExternalVolume) -> Bool {
        guard !preview, activity == nil, needsRecoveryVerification(volume),
              volume.mount?.readOnly == true else { return false }
        return true
    }

    /// Verifies the interrupted write session on the device and, if every
    /// independent NTFS check passes, restores read-write at the original
    /// path. The service keeps the protection record and read-only mount on
    /// any failure. A possible in-flight write is surfaced before the call so
    /// the user can preserve source files and verify affected copies.
    func verifyAndRecover(diskID: UInt64) {
        guard activity == nil, let disk = disks.first(where: { $0.id == diskID }),
              canVerifyAndRecover(disk) else { return }
        select(diskID)
        setMessage(nil)
        activityVolume = diskID
        activity = .verifying
        recoveryCancelRequested = false
        verificationStage = "recovery.stageConnecting"
        let name = diskLabel(disk)
        let size = transferSize
        pendingRecoveryConfirmations[disk.id] = size
        Task {
            defer {
                if activity == .verifying { activity = nil }
                if activityVolume == diskID { activityVolume = nil }
                verificationStage = nil
                recoveryCancelRequested = false
                scheduleRefresh()
            }
            do {
                verificationStage = "recovery.stageVerifying"
                try await Task.detached(priority: .utility) {
                    try MountServiceClient.verifyAndRecover(disk, transferSize: size)
                }.value
                guard !sleeping else { return }
                verificationStage = "recovery.stageConfirming"
                // Only clear the warning after the system mount table and the
                // current driver session both confirm read-write.
                let current = try await Task.detached(priority: .utility) {
                    try MountServiceClient.confirmReadWrite(disk, transferSize: size)
                }.value
                recoveryConfirmed(current, showNotice: true)
            } catch {
                guard !sleeping else { return }
                let detail = error.localizedDescription
                if detail.hasPrefix(Disks.recoveryCancelledMessage) {
                    pendingRecoveryConfirmations.removeValue(forKey: disk.id)
                    setMessage(InterfaceMessage("notice.recoveryCancelled", arguments: [name]))
                    return
                }
                let key = detail == Mounting.confirmationPendingMessage ? "error.recoveryConfirm" : recoveryErrorKey(detail)
                if key != "error.recoveryConfirm" && key != "error.recoveryGeneric" &&
                    !(key == "error.recoveryRemount" && detail.contains(Mounting.confirmationPendingMessage)) {
                    pendingRecoveryConfirmations.removeValue(forKey: disk.id)
                }
                setMessage(InterfaceMessage(key, arguments: [name]), error: true, diagnostic: detail)
            }
        }
    }

    private func recoveryConfirmed(_ volume: ExternalVolume, showNotice: Bool) {
        pendingRecoveryConfirmations.removeValue(forKey: volume.id)
        pausedTargets.removeValue(forKey: .volume(volume.connection))
        driverWarnings.removeAll { $0.scope == .volume(volume.connection) }
        if showNotice { setMessage(InterfaceMessage("notice.recoveryRestored", arguments: [diskLabel(volume)])) }
    }

    /// Asks the service to stop an in-flight verification. Cancelling before
    /// the protection record is archived keeps the record and read-only mount.
    func cancelRecovery() {
        guard activity == .verifying, !recoveryCancelRequested else { return }
        recoveryCancelRequested = true
        verificationStage = "recovery.stageCancelling"
        Task.detached(priority: .utility) {
            try? MountServiceClient.cancelVerifyAndRecover()
        }
    }

    /// Lets the user compare a source file with its affected copy on the
    /// volume by SHA-256. Read-only and available while the volume is pending
    /// verification, so the content-check path works before restoring writes.
    func verifyCopy() {
        guard !preview, activity == nil else { return }
        activity = .checkingCopy
        Task {
            defer { if activity == .checkingCopy { activity = nil } }
            let sourcePicker = NSOpenPanel()
            sourcePicker.title = language.text("copyCheck.titleSource")
            sourcePicker.prompt = language.text("copyCheck.choose")
            sourcePicker.canChooseFiles = true
            sourcePicker.canChooseDirectories = false
            sourcePicker.allowsMultipleSelection = false
            guard await sourcePicker.begin() == .OK, let source = sourcePicker.url else { return }

            let copyPicker = NSOpenPanel()
            copyPicker.title = language.text("copyCheck.titleCopy")
            copyPicker.prompt = language.text("copyCheck.choose")
            copyPicker.canChooseFiles = true
            copyPicker.canChooseDirectories = false
            copyPicker.allowsMultipleSelection = false
            if let selected, let mount = selected.mount {
                copyPicker.directoryURL = URL(fileURLWithPath: mount.path, isDirectory: true)
            }
            guard await copyPicker.begin() == .OK, let copy = copyPicker.url else { return }

            let name = copy.lastPathComponent
            setMessage(InterfaceMessage("copyCheck.checking", arguments: [name]))
            do {
                let outcome = try await Task.detached(priority: .utility) {
                    try ContentVerification.compare(source: source, copy: copy)
                }.value
                switch outcome {
                case .match:
                    setMessage(InterfaceMessage("copyCheck.match", arguments: [name]))
                case .mismatch(let sourceHash, let copyHash):
                    setMessage(InterfaceMessage("copyCheck.mismatch", arguments: [name]), error: true,
                               diagnostic: "source SHA-256: \(sourceHash)\ncopy SHA-256: \(copyHash)")
                }
            } catch {
                setMessage(InterfaceMessage("copyCheck.failed", arguments: [name]), error: true,
                           diagnostic: error.localizedDescription)
            }
        }
    }

    private func recoveryErrorKey(_ detail: String) -> String {
        if detail.contains(Disks.recoveryHardwareUnknownMessage) { return "error.recoveryHardwareUnknown" }
        if detail.contains(Disks.recoveryIdentityMismatchMessage) { return "error.recoveryIdentityMismatch" }
        if detail.contains(Disks.recoverySerialUnreadableMessage) { return "error.recoverySerialUnreadable" }
        if detail.contains(Disks.recoveryIdentityHistoryMissingMessage) { return "error.recoveryIdentityHistoryMissing" }
        if detail.hasPrefix(Disks.recoveryCancelledMessage) { return "notice.recoveryCancelled" }
        if detail.hasPrefix(Disks.recoveryWriterBusyMessage) { return "error.recoveryBusy" }
        if detail.hasPrefix(Disks.recoveryVerifyFailedMessage) || detail.contains("journal:")
            || detail.contains("dirty:") || detail.contains("bitmap:") { return "error.recoveryVerify" }
        if detail.hasPrefix(Disks.recoveryRemountFailedMessage) { return "error.recoveryRemount" }
        if detail.hasPrefix(Disks.recoveryConfirmFailedMessage) { return "error.recoveryConfirm" }
        return "error.recoveryGeneric"
    }

    private func driverIssueKey(_ detail: String) -> String? {
        if detail.hasPrefix(Disks.ejectWriteFailureMessage) { return "error.ejectWrite" }
        if detail.hasPrefix(Disks.ejectUnconfirmedMessage) { return "error.ejectUnconfirmed" }
        if detail.hasPrefix(Disks.pendingRecoveryMessage) { return "error.pendingRecovery" }
        return nil
    }

    private func checkDriverStatus(_ volumes: [ExternalVolume]) {
        for volume in volumes where !ejectedDevices.contains(volume.deviceConnection) {
            pendingChecks[volume.connection] = volume
        }
        guard !checkingDriver, !pendingChecks.isEmpty, !sleeping else { return }
        checkingDriver = true
        Task {
            defer {
                checkingDriver = false
                scheduleDisconnectedPoll()
                scheduleAutomaticMountRetry()
            }
            while !sleeping, let (_, disk) = pendingChecks.popFirst() {
                if disconnectedChecks[disk.id] != nil {
                    await checkDisconnectedDriver(disk)
                    continue
                }
                let awaitingConfirmation = pendingMountConfirmations[disk.id]
                if awaitingConfirmation != nil, activityVolume == disk.id, activity == .mounting { continue }
                if activityVolume == disk.id, activity == .verifying { continue }
                var automaticAttempt: AutomaticMountPreflight.Attempt?
                do {
                    if let size = pendingRecoveryConfirmations[disk.id], disk.isWritable {
                        let confirmed = try await Task.detached(priority: .utility) {
                            try MountServiceClient.confirmReadWrite(disk, transferSize: size)
                        }.value
                        guard !sleeping, activity == nil, pendingRecoveryConfirmations[disk.id] != nil,
                              let current = disks.first(where: { $0.id == disk.id }), let mount = confirmed.mount,
                              current.mount?.matchesMount(mount) == true else {
                            scheduleRefresh()
                            continue
                        }
                        recoveryConfirmed(current, showNotice: selection == disk.id)
                    } else if let size = awaitingConfirmation {
                        let confirmed = try await Task.detached(priority: .utility) {
                            try MountServiceClient.confirmReadWrite(disk, transferSize: size)
                        }.value
                        guard !sleeping, isMountConfirmationPending(disk) else { continue }
                        guard activity == nil, let mount = confirmed.mount,
                              let current = disks.first(where: { $0.id == disk.id }),
                              current.mount?.matchesMount(mount) == true else {
                            scheduleRefresh()
                            continue
                        }
                        mountConfirmed(current, showNotice: selection == disk.id || failedMountID == disk.id)
                    } else {
                        if automaticMountPreflight.tracks(disk) {
                            guard currentAutomaticMountTarget(disk) != nil,
                                  let attempt = automaticMountPreflight.begin(disk, now: .now()) else { continue }
                            automaticAttempt = attempt
                        }
                        try await Task.detached(priority: .utility) { try MountServiceClient.status(disk) }.value
                        if let attempt = automaticAttempt {
                            if let current = currentAutomaticMountTarget(disk),
                               automaticMountPreflight.succeeded(attempt, matching: current) {
                                scheduleRefresh()
                            } else {
                                automaticMountPreflight.discard(attempt)
                            }
                        }
                    }
                    if awaitingConfirmation == nil, !sleeping, activity == nil, disk.isWritable, failedMountID == disk.id,
                       let current = disks.first(where: { $0.id == disk.id }),
                       current.isWritable, !isPaused(current) {
                        setMessage(InterfaceMessage("notice.mounted", arguments: [current.name]))
                    }
                } catch {
                    let detail = error.localizedDescription
                    guard !ejectedDevices.contains(disk.deviceConnection) else {
                        if let attempt = automaticAttempt { automaticMountPreflight.discard(attempt) }
                        continue
                    }
                    if driverIssueKey(detail) != nil {
                        if let attempt = automaticAttempt { automaticMountPreflight.discard(attempt) }
                        else if automaticMountPreflight.tracks(disk) { automaticMountPreflight.remove(disk.id) }
                        pendingMountConfirmations.removeValue(forKey: disk.id)
                        pendingRecoveryConfirmations.removeValue(forKey: disk.id)
                        warnDriver(disk, detail: detail)
                    } else if awaitingConfirmation != nil, isMountConfirmationPending(disk),
                              detail == Mounting.confirmationEndedMessage || detail.hasPrefix(Mounting.driverReadOnlyMessage) {
                        pendingMountConfirmations.removeValue(forKey: disk.id)
                        if activity == nil, selection == disk.id { mountFailed(disk, detail: detail) }
                    } else if let attempt = automaticAttempt {
                        if let current = currentAutomaticMountTarget(disk),
                           automaticMountPreflight.failed(attempt, matching: current, detail: detail, now: .now()) {
                            if automaticMountPreflight.failureDetail(for: current) != nil { scheduleRefresh() }
                            else { scheduleAutomaticMountRetry() }
                        } else {
                            automaticMountPreflight.discard(attempt)
                        }
                    }
                }
            }
        }
    }

    private func checkDisconnectedDriver(_ disk: ExternalVolume) async {
        let result = await Task.detached(priority: .utility) {
            Result { try MountServiceClient.status(disk) }
        }.value
        guard let check = disconnectedChecks[disk.id], !ejectedDevices.contains(disk.deviceConnection) else { return }
        switch result {
        case .success:
            if !Disks.isMediaConnected(disk.id) {
                disconnectedChecks.removeValue(forKey: disk.id)
                pendingMountConfirmations.removeValue(forKey: disk.id)
                pendingRecoveryConfirmations.removeValue(forKey: disk.id)
                if !disconnectedChecks.values.contains(where: { $0.volume.deviceConnection == disk.deviceConnection }),
                   let warning = pausedTargets[.device(disk.deviceConnection)],
                   warning.detail.hasPrefix(Disks.disconnectPendingMessage) {
                    pausedTargets.removeValue(forKey: warning.scope)
                    driverWarnings.removeAll { $0.scope == warning.scope }
                }
                return
            }
            if DispatchTime.now() >= check.deadline {
                // The inventory temporarily omitted a still-live medium. Keep
                // its identity for future driver notifications without warning
                // about a disconnect that has not actually happened.
                disconnectedChecks[disk.id]?.warned = true
                return
            }
        case .failure(let error):
            let detail = error.localizedDescription
            if let issue = driverIssueKey(detail), issue != "error.ejectUnconfirmed" {
                disconnectedChecks.removeValue(forKey: disk.id)
                pendingMountConfirmations.removeValue(forKey: disk.id)
                pendingRecoveryConfirmations.removeValue(forKey: disk.id)
                warnDriver(disk, detail: detail)
                return
            } else if detail.hasPrefix(Disks.ejectUnconfirmedMessage) {
                // The process exit can precede the final status pipe record.
                // Keep looking for an explicit write failure even after warning.
                warnDriver(disk, detail: detail)
            }
        }
        if !check.warned, DispatchTime.now() >= check.deadline {
            disconnectedChecks[disk.id]?.warned = true
            if pausedTargets[.device(disk.deviceConnection)] == nil {
                warnDriver(disk, detail: Disks.disconnectPendingMessage)
            }
        }
    }

    private func scheduleDisconnectedPoll() {
        guard disconnectedPoll == nil, !sleeping,
              disconnectedChecks.values.contains(where: { !$0.warned }) else { return }
        disconnectedPoll = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self else { return }
            disconnectedPoll = nil
            checkDriverStatus(disconnectedChecks.values.filter { !$0.warned }.map(\.volume))
        }
    }

    private func warnDriver(_ disk: ExternalVolume, detail: String, repeated: Bool = false) {
        let device = disk.deviceConnection
        let key = detail.hasPrefix(Disks.disconnectPendingMessage) ? "error.disconnectUnconfirmed"
            : driverIssueKey(detail) ?? "error.ejectUnconfirmed"
        let scope: DriverWarning.Scope = key == "error.pendingRecovery" ? .volume(disk.connection) : .device(device)
        let warning = DriverWarning(device: device, scope: scope,
                                    message: InterfaceMessage(key, arguments: [diskLabel(disk)]), detail: detail)
        if let old = pausedTargets[scope] {
            if old.writeFailed || old == warning {
                if repeated { presentDriverWarning(old, first: true) }
                return
            }
        }
        pausedTargets[scope] = warning
        presentDriverWarning(warning, first: repeated)
    }

    private func presentDriverWarning(_ warning: DriverWarning, first: Bool) {
        driverWarnings.removeAll { $0.scope == warning.scope }
        driverWarnings.insert(warning, at: first ? 0 : driverWarnings.endIndex)
        if selected?.deviceConnection == warning.device, message?.key.hasPrefix("error.recovery") != true {
            setMessage(nil)
        }
    }

    func acknowledgeDriverWarning() {
        guard !driverWarnings.isEmpty else { return }
        let warning = driverWarnings.removeFirst()
        // An old offline UI scope may be dismissed, while the service's durable
        // protection record continues to govern any future reconnection.
        if !Disks.isDeviceConnected(warning.device) { pausedTargets.removeValue(forKey: warning.scope) }
    }

    func eject() {
        guard let selected else { return }
        eject(diskID: selected.id)
    }

    func eject(diskID: UInt64) {
        guard !preview, activity == nil, let target = disks.first(where: { $0.id == diskID }) else { return }
        guard !isConfirmingMountOnDevice(target) else { return }
        select(diskID)
        if let warning = blockingEjectWarning(target) {
            presentDriverWarning(warning, first: true)
            return
        }
        // An eject request cancels deferred read-write requests for this device.
        pendingMounts = pendingMounts.filter { $0.value.volume.deviceConnection != target.deviceConnection }
        for disk in disks where disk.deviceConnection == target.deviceConnection { automaticMountPreflight.remove(disk.id) }
        // If eject leaves another partition on this disk unmounted, keep it eligible for a manual retry.
        sessionAttempts.formUnion(disks.lazy.filter { $0.deviceConnection == target.deviceConnection }.map(\.connection))
        activityVolume = target.id
        activity = .ejecting
        setMessage(InterfaceMessage("notice.ejecting", arguments: [target.name]))
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try MountServiceClient.eject(target) }.value
                try confirmEjection(target)
            } catch {
                let detail = error.localizedDescription
                if detail.hasPrefix(Disks.ejectBusyMessage) {
                    setMessage("error.ejectBusy", error: true, diagnostic: detail)
                } else if detail.hasPrefix(Disks.ejectPendingMessage) {
                    setMessage("error.ejectPending", error: true, diagnostic: detail)
                } else if detail.hasPrefix(Disks.pendingRecoveryMessage) {
                    setMessage("error.pendingRecoveryEject", error: true, diagnostic: detail)
                    checkDriverStatus(disks.filter { $0.deviceConnection == target.deviceConnection })
                } else {
                    warnDriver(target, detail: detail, repeated: true)
                }
                if !detail.hasPrefix(Disks.ejectWriteFailureMessage) && !detail.hasPrefix(Disks.pendingRecoveryMessage) {
                    failedEjectID = target.id
                }
            }
            activityVolume = nil
            activity = nil
            await refresh()
        }
    }

    private func confirmEjection(_ target: ExternalVolume) throws {
        if let warning = blockingEjectWarning(target) { throw EZError(warning.detail) }
        pausedTargets.removeValue(forKey: .device(target.deviceConnection))
        driverWarnings.removeAll { $0.device == target.deviceConnection }
        disconnectedChecks = disconnectedChecks.filter { $0.value.volume.deviceConnection != target.deviceConnection }
        saveEjections(ejectedDevices.union([target.deviceConnection]))
        if let receiptVolume, disks.contains(where: {
            $0.id == receiptVolume && $0.deviceConnection == target.deviceConnection
        }) {
            self.receiptVolume = nil
            receipt = nil
        }
        disks.removeAll { $0.deviceConnection == target.deviceConnection }
        selection = disks.first?.id
        setMessage(InterfaceMessage("notice.ejected", arguments: [target.name]))
        ejectNoticeDevice = target.deviceConnection
    }

    private func blockingEjectWarning(_ target: ExternalVolume) -> DriverWarning? {
        if let fault = pausedTargets[.device(target.deviceConnection)], fault.writeFailed { return fault }
        return pausedTargets.values.first { $0.device == target.deviceConnection && $0.needsVerification }
    }

    var canRetryEject: Bool {
        guard let failedEjectID, let target = disks.first(where: { $0.id == failedEjectID }) else { return false }
        return activity == nil && !isConfirmingMountOnDevice(target) && blockingEjectWarning(target) == nil
    }

    func canRetryEjectWarning(_ warning: DriverWarning) -> Bool {
        guard let failedEjectID, let target = disks.first(where: { $0.id == failedEjectID }) else { return false }
        return canRetryEject && target.deviceConnection == warning.device && !warning.writeFailed && !warning.needsVerification
    }

    func retryFailedEject() {
        if canRetryEject, let failedEjectID { eject(diskID: failedEjectID) }
    }

    func openDiskPermission() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }
        copyMountHelperPath()
        guard NSWorkspace.shared.open(url), !preview else { return }
        watchDiskPermission()
    }

    private func watchDiskPermission() {
        guard diskPermissionWatch == nil else { return }
        waitingForDiskPermission = true
        diskPermissionWatch = Task { [weak self] in
            // Check only the signed service while System Settings is open. A less
            // frequent idle recycle handles systems that cache a process's denial.
            let deadline = DispatchTime.now() + .seconds(300)
            var nextRecycle = DispatchTime.now() + .seconds(12)
            while !Task.isCancelled, DispatchTime.now() < deadline {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard !self.sleeping, self.activity == nil, !self.checkingDependencies,
                      !self.preparingDependency, self.awaitingDependency == nil else { continue }
                let recycle = DispatchTime.now() >= nextRecycle
                if recycle { nextRecycle = DispatchTime.now() + .seconds(15) }
                let access = await Task.detached(priority: .utility) {
                    MountServiceClient.fullDiskAccess(refreshServiceIfDenied: recycle)
                }.value
                guard !Task.isCancelled else { return }
                if access == .denied {
                    self.updatePendingMountReasons(access: access)
                } else if access == .granted {
                    await self.checkDependencies()
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.waitingForDiskPermission = false
            self.diskPermissionWatch = nil
        }
    }

    func copyMountHelperPath() {
        let path = SystemDriver.serviceBundle.path
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    func revealMountService() {
        NSWorkspace.shared.activateFileViewerSelecting([SystemDriver.serviceBundle])
    }

    func openExtensionApproval() {
        let link = if #available(macOS 13.0, *) {
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"
        } else {
            "x-apple.systempreferences:com.apple.preference.security?General"
        }
        if let url = URL(string: link), NSWorkspace.shared.open(url), !preview {
            watchApproval(.extensionApproval)
        }
    }

    private func stopApprovalWatch() {
        approvalWatch?.cancel()
        approvalWatch = nil
        approvalWatchKind = nil
    }

    private func watchApproval(_ kind: ApprovalWatchKind) {
        guard approvalWatchKind != kind else { return }
        stopApprovalWatch()
        approvalWatchKind = kind
        let fromSetup = setup
        approvalWatch = Task { [weak self] in
            let deadline = DispatchTime.now() + .seconds(300)
            while !Task.isCancelled, DispatchTime.now() < deadline {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard !self.sleeping, !self.preparingDependency, !self.checkingDependencies else { continue }
                let ready = await Task.detached(priority: .utility) {
                    switch kind {
                    case .backgroundService: return Dependencies.inspectService(fromSetup: fromSetup).path != nil
                    case .extensionApproval:
                        if case .loaded = MacFUSEExtension.inspect() { return true }
                        return false
                    }
                }.value
                guard !Task.isCancelled else { return }
                if ready { await self.checkDependencies() }
            }
            guard !Task.isCancelled else { return }
            self?.stopApprovalWatch()
        }
    }

    func openSoftwareUpdate() {
        let link = if #available(macOS 13.0, *) {
            "x-apple.systempreferences:com.apple.Software-Update-Settings.extension"
        } else {
            "x-apple.systempreferences:com.apple.preference.softwareupdate"
        }
        if let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
    }

    func retryFailedMount() {
        guard activity == nil, let failedMountID,
              let target = disks.first(where: { $0.id == failedMountID }) else { return }
        if needsDiskPermission, systemReport?.fullDiskAccess == .denied {
            watchDiskPermission()
            Task { await checkDependencies() }
            return
        }
        if let size = pendingMountConfirmations[target.id] {
            select(target.id)
            runMount(target, transferSize: size, confirmOnly: true)
        } else {
            startMount(diskID: target.id)
        }
    }

    private func showMountFailure(_ detail: String) {
        let (cause, recovery) = Mounting.failureParts(detail)
        let lower = cause.lowercased()
        if cause.hasPrefix(Mounting.releasePendingMessage) {
            setMessage("error.mountReleasePending", error: true, diagnostic: detail)
        } else if cause.hasPrefix(Disks.mountIdentityMissingMessage) {
            setMessage("error.mountIdentityMissing", error: true, diagnostic: detail)
        } else if let failure = Mounting.mountPointFailure(in: cause) {
            let message: InterfaceMessage
            switch (failure.conflict, failure.code) {
            case (.mountedVolume, _):
                message = "error.mountPointOtherVolume"
            case (.directory, _):
                message = "error.mountPointDirectory"
            case (.symbolicLink, _):
                message = "error.mountPointLink"
            case (.existingItem, _):
                message = "error.mountPointExistingItem"
            case (_, EEXIST), (_, EBUSY):
                message = "error.mountPointOccupied"
            case (_, EINVAL):
                message = "error.mountPointInvalid"
            case (_, EACCES), (_, EPERM):
                message = "error.mountPointPermission"
            default:
                message = "error.mountPointUnavailable"
            }
            setMessage(message, error: true, diagnostic: detail)
        } else if recovery == .driverReadOnly {
            setMessage("error.driverReadOnly", error: true, diagnostic: detail)
        } else if lower.contains("system extension blocked") || lower.contains("the system extension required for mounting macfuse")
            || lower.contains("the macfuse kernel extension is not loaded") || lower.contains("allow loading system software") {
            setMessage("error.extensionApproval", error: true, diagnostic: detail, needsExtensionApproval: true)
        } else if lower.contains("operation not permitted") || lower.contains("permission denied") {
            setMessage("error.permission",
                       error: true, diagnostic: detail, needsDiskPermission: true)
        } else if lower.contains("hibernated") {
            setMessage("error.hibernated",
                       error: true, diagnostic: detail)
        } else if lower.contains("resource busy") || lower.contains("dissented") {
            setMessage("error.busy", error: true, diagnostic: detail)
        } else {
            setMessage("error.mount",
                       error: true, diagnostic: detail)
        }
        mountRecovery = recovery
    }

    func chooseCopy() {
        guard !preview else { return }
        guard activity == nil, let selected, let mount = selected.mount, selected.isWritable, !isPaused(selected) else { return }
        activity = .choosingCopy
        Task {
            defer { if activity == .choosingCopy { activity = nil } }
            let picker = NSOpenPanel()
            picker.title = language.text("copy.chooseSource")
            picker.message = language.text("copy.defaultDestination", selected.name)
            picker.prompt = language.text("button.choose")
            picker.canChooseFiles = true
            picker.canChooseDirectories = true
            picker.allowsMultipleSelection = true
            let chooseOtherFolder = NSButton(checkboxWithTitle: language.text("copy.chooseOtherFolder"),
                                             target: nil, action: nil)
            chooseOtherFolder.sizeToFit()
            picker.accessoryView = chooseOtherFolder
            picker.isAccessoryViewDisclosed = true
            guard await picker.begin() == .OK, !picker.urls.isEmpty else { return }
            let sources = picker.urls

            let root = URL(fileURLWithPath: mount.path, isDirectory: true)
            var directory = root
            if chooseOtherFolder.state == .on {
                let destination = NSOpenPanel()
                destination.title = language.text("copy.chooseDestination", selected.name)
                destination.prompt = language.text("copy.start")
                destination.directoryURL = root
                destination.canChooseFiles = false
                destination.canChooseDirectories = true
                destination.canCreateDirectories = false
                guard await destination.begin() == .OK, let selectedDirectory = destination.url else { return }
                directory = selectedDirectory
            }
            guard !isPaused(selected) else { return }
            copy(sources, to: directory, on: selected)
        }
    }

    func showVolume() {
        guard let selected else { return }
        showVolume(diskID: selected.id)
    }

    func showVolume(diskID: UInt64) {
        guard !preview, let target = disks.first(where: { $0.id == diskID }),
              let mount = target.mount, canOpenInFinder(target) else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: mount.path, isDirectory: true))
    }

    func canOpenInFinder(_ volume: ExternalVolume) -> Bool {
        guard let mount = volume.mount else { return false }
        return mount.readOnly || !isPaused(volume)
    }

    func revealReceipt() {
        guard !preview, let receipt = visibleReceipt else { return }
        NSWorkspace.shared.activateFileViewerSelecting([receipt.destination])
    }

    func cancelCopy() {
        guard !preview, activity == .copying, !cancellationRequested else { return }
        cancellationRequested = true
        copyWorker?.cancel()
        setMessage("copy.waiting")
    }

    private func copy(_ sources: [URL], to directory: URL, on volume: ExternalVolume) {
        activity = .copying
        progress = nil
        receipt = nil
        receiptVolume = nil
        setMessage("copy.scanning")
        let (updates, updatesSink) = AsyncStream.makeStream(of: CopyProgress.self, bufferingPolicy: .bufferingNewest(1))
        let worker = Task.detached(priority: .userInitiated) {
            defer { updatesSink.finish() }
            let mount = try Disks.copyMount(for: volume)
            return try VerifiedCopy.run(sources: sources, directory: directory, expectedMount: mount,
                                        validateBeforePublish: { try MountServiceClient.status(volume) }) {
                updatesSink.yield($0)
            }
        }
        copyWorker = worker
        Task {
            for await update in updates { progress = update }
            do {
                let result = try await worker.value
                receiptVolume = volume.id
                receipt = result
                setMessage(nil)
            } catch is CancellationError {
                setMessage("copy.cancelled")
            } catch {
                if driverIssueKey(error.localizedDescription) != nil {
                    warnDriver(volume, detail: error.localizedDescription, repeated: true)
                } else {
                    setMessage("copy.failed", error: true, diagnostic: error.localizedDescription)
                }
            }
            copyWorker = nil
            cancellationRequested = false
            progress = nil
            activity = nil
            await refresh()
        }
    }

    private func setMessage(_ text: InterfaceMessage?, error: Bool = false, diagnostic: String? = nil,
                            needsDiskPermission: Bool = false, needsExtensionApproval: Bool = false) {
        displayingScanError = false
        ejectNoticeDevice = nil
        if message != text { message = text }
        if isError != error { isError = error }
        if self.diagnostic != diagnostic { self.diagnostic = diagnostic }
        if self.needsDiskPermission != needsDiskPermission { self.needsDiskPermission = needsDiskPermission }
        if self.needsExtensionApproval != needsExtensionApproval { self.needsExtensionApproval = needsExtensionApproval }
        if mountRecovery != nil { mountRecovery = nil }
        if failedMountID != nil { failedMountID = nil }
        if failedEjectID != nil { failedEjectID = nil }
    }
}
