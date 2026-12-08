import Foundation

extension HostConnection {
    /// Loads this host's config again now (a note or checklist write met a 409, or its widget is gone): the panel
    /// then shows the computer's settings instead of this phone's older copy.
    public func reloadConfigForEdit() {
        load(.config, force: true)
    }
}
