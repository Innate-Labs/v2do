import AppKit

// 正常 Dock app（有图标、有主窗口），录音状态仍通过菜单栏图标指示
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run() // run() 不返回，delegate 由闭包持有不会被释放
}
