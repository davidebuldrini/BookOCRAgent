import AppKit
import SwiftUI

private struct ToolbarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ControlPanelView: View {
    @ObservedObject var appState: AppState
    @State private var showingOptions = false

    var body: some View {
        VStack(spacing: 0) {
            toolbarSection

            if showsEditor {
                Divider()

                AutoScrollTextEditor(
                    text: Binding(
                        get: { appState.scanTextSession.text },
                        set: { appState.scanTextSession.text = $0 }
                    ),
                    pageCount: appState.scanTextSession.pageCount,
                    debugSession: appState.regionManager.visionDebugSessionAccess,
                    onManualEdit: {
                        appState.scanTextSession.invalidateTextRanges()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: showsEditor ? .infinity : nil,
            alignment: .top
        )
        .frame(minWidth: ControlPanelPositionStore.minSize.width)
        .onPreferenceChange(ToolbarHeightKey.self) { height in
            syncPanelLayout(toolbarHeight: height)
        }
        .onChange(of: showsEditor) { _, isVisible in
            if isVisible {
                AppDelegate.shared?.syncControlPanelLayout(
                    editorVisible: true,
                    toolbarHeight: 0
                )
            }
        }
    }

    private var toolbarSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    appState.toggleScan()
                } label: {
                    Image(systemName: appState.loopController.isRunning ? "pause.fill" : "play.fill")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canToggleScan)
                .help(
                    appState.loopController.isRunning
                        ? "Metti in pausa"
                        : "Avvia o riprendi scansione"
                )

                Button {
                    appState.step()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canStep)
                .help("Scansiona pagina corrente; le pressioni successive girano pagina e scansionano")

                Divider()
                    .frame(height: 18)

                Button {
                    appState.scanTextSession.clear()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 28, height: 22)
                }
                .help("Clear")

                Button {
                    appState.scanTextSession.saveToDisk(
                        suggestedName: appState.scanTextSuggestedSaveName
                    )
                } label: {
                    Image(systemName: "internaldrive.fill")
                        .frame(width: 28, height: 22)
                }
                .help("Salva...")

                Spacer()

                if appState.scanTextSession.pageCount > 0 {
                    Text(pageCountLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .controlSize(.large)

            Text(appState.loopController.state.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !appState.hasScreenRecording || !appState.hasAccessibility {
                VStack(alignment: .leading, spacing: 6) {
                    if !appState.hasScreenRecording {
                        Button("Abilita registrazione schermo...") {
                            appState.openScreenRecordingSettings()
                        }
                        .controlSize(.small)
                    }

                    if !appState.hasAccessibility {
                        Button("Abilita accessibilità...") {
                            appState.openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    showingOptions.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text(showingOptions ? "Nascondi opzioni" : "Opzioni")
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(showingOptions ? 180 : 0))
                            .font(.caption2)
                    }
                }
                .controlSize(.small)

                Spacer()
            }

            if showingOptions {
                Divider()
                OptionsView(
                    profileStore: appState.profileStore,
                    isRunning: appState.loopController.isRunning
                )
                .frame(width: ControlPanelPositionStore.optionsWidth)
            }
        }
        .padding(12)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ToolbarHeightKey.self,
                    value: geometry.size.height
                )
            }
        }
    }

    private var showsEditor: Bool {
        !appState.scanTextSession.text.isEmpty
    }

    private func syncPanelLayout(toolbarHeight: CGFloat) {
        AppDelegate.shared?.syncControlPanelLayout(
            editorVisible: showsEditor,
            toolbarHeight: toolbarHeight
        )
    }

    private var pageCountLabel: String {
        appState.scanTextSession.pageCount == 1
            ? "1 pagina"
            : "\(appState.scanTextSession.pageCount) pagine"
    }
}
