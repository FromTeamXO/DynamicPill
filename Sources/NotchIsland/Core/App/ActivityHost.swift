import AppKit

@MainActor
protocol ActivityHost: AnyObject {
    func start()
    func stop()
    func showPanel(tab: ActivityTab?)
    func hidePanel()
    func togglePanel()
    func primaryAnchorScreen() -> NSScreen?
}
