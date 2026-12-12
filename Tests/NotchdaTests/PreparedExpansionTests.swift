import Testing
@testable import Notchda

@Suite struct PreparedExpansionTests {
    private func model() -> AppState {
        let model = ReadmeDemo.makeModel(scene: .media)
        model.isReadmeDemo = false
        model.presentation = .collapsed
        model.activeTab = .home
        model.presentedTab = .home
        model.contentPreparationAvailable = true
        return model
    }

    @Test func expansionWaitsForItsRequestedContent() async {
        let model = model()
        model.openMedia()
        #expect(model.presentation == .collapsed)
        model.contentPrepared(for: .shelf)
        #expect(model.presentation == .collapsed)
        model.contentPrepared(for: .media)
        #expect(model.presentation == .collapsed)
        #expect(await eventually { model.presentation == .expanded })
    }

    @Test func cancellationPreventsPreparedExpansionFromReopening() async {
        let model = model()
        model.openMedia()
        model.contentPrepared(for: .media)
        model.resetTransientInteractions()
        try? await Task.sleep(for: .milliseconds(20))
        #expect(model.presentation == .collapsed)
    }

    @Test func stalePreparedCallbackCannotResumeReplacementRequest() async {
        let model = model()
        model.openMedia()
        model.contentPrepared(for: .media)
        model.resetTransientInteractions()
        model.openClipboardHistory()
        await Task.yield()
        #expect(model.presentation == .collapsed)
        model.contentPrepared(for: .shelf)
        #expect(await eventually { model.presentation == .expanded })
    }

    @Test func noOpCollapseDoesNotChangeTheNextExpansionTab() async {
        let model = model()
        model.resetTransientInteractions()
        model.setAnimationPreviewExpanded(true)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(model.presentation == .expanded)
        #expect(model.activeTab == .home)
        #expect(model.isHovering)
    }
}
