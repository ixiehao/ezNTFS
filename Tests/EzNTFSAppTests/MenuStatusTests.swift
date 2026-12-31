@testable import EzNTFSApp
import Testing

@MainActor
struct MenuStatusTests {
    @Test func visibleMenuStatusReflectsMixedVolumeStates() {
        let model = AppModel(preview: .multiple)
        #expect(model.menuStatusIcon == "menu-drive-mark")
        #expect(model.menuStatusTitle == model.language.text("menu.volumeStatus", "1", "3"))
        #expect(model.disks.map { model.diskStateKey($0) } == ["disk.writable", "disk.unmounted", "disk.readOnly"])
        for disk in model.disks {
            #expect(model.menuDiskLabel(disk).contains(model.language.text(model.diskStateKey(disk))))
        }
    }

    @Test func operationsAndSafetyWarningsTakePriorityOverWritableState() {
        let ready = AppModel(preview: .ready)
        #expect(ready.menuStatusIcon == TablerIcon.checked.rawValue)
        let copying = AppModel(preview: .copying)
        #expect(copying.menuStatusIcon == TablerIcon.pending.rawValue)
        #expect(copying.menuActivityTitle == copying.language.text("copy.checking"))
        let warning = AppModel(preview: .writeFailure)
        #expect(warning.menuStatusIcon == TablerIcon.error.rawValue)
        #expect(warning.menuStatusTitle == warning.language.text("disk.attention"))
        let recovery = AppModel(preview: .pendingRecovery)
        #expect(recovery.menuStatusIcon == TablerIcon.error.rawValue)
        #expect(recovery.disks.first.map { recovery.diskStateKey($0) } == "disk.recoveryPending")
        let ejected = AppModel(preview: .ejected)
        #expect(ejected.menuStatusIcon == TablerIcon.checked.rawValue)
        #expect(ejected.menuStatusTitle == ejected.language.text("disk.ejected"))
    }

    @Test func environmentFailureRemainsVisibleWithNoDisks() {
        let dependencies = AppModel(preview: .dependencies)
        #expect(dependencies.menuStatusIcon == TablerIcon.error.rawValue)
        let access = AppModel(health: .fullDiskAccess)
        #expect(access.menuStatusIcon == TablerIcon.error.rawValue)
        #expect(access.menuStatusTitle == access.language.text("health.fullDiskAccessTitle"))
        let unknown = AppModel(health: .extensionUnknown)
        #expect(unknown.menuStatusIcon == TablerIcon.pending.rawValue)
        #expect(unknown.menuStatusTitle == unknown.language.text("health.hero.extensionUnknownTitle"))
    }
}
