import SwiftUI
import UIKit

/// Routes between the paste screen (no text) and the reading surface, with a soft
/// crossfade + settle between screens instead of a hard swap.
struct ContentView: View {
    let viewModel: ReaderViewModel
    let ideas: IdeasViewModel
    let pdfImporter: PDFImportCoordinator

    private enum Route: Equatable { case link, resume, paste, review, reading }

    private var route: Route {
        if viewModel.pendingLink != nil { return .link }
        if (viewModel.pendingResume != nil || viewModel.isLibraryPresented),
           viewModel.state == .idle { return .resume }
        if viewModel.state == .idle { return .paste }
        if viewModel.state == .completed { return .review }
        return .reading
    }

    var body: some View {
        ZStack {
            switch route {
            case .link:
                LinkFallbackView(viewModel: viewModel, pdfImporter: pdfImporter).transition(screenTransition)
            case .resume:
                ResumeView(
                    viewModel: viewModel,
                    candidate: viewModel.pendingResume,
                    onReviewPDF: { documentID in
                        viewModel.overlayPresented()
                        pdfImporter.openProof(documentID: documentID)
                    })
                    .transition(screenTransition)
            case .paste:
                PasteView(viewModel: viewModel, pdfImporter: pdfImporter).transition(screenTransition)
            case .review:
                ReviewView(viewModel: viewModel).transition(screenTransition)
            case .reading:
                ReadingView(viewModel: viewModel, ideas: ideas).transition(screenTransition)
            }
        }
        .animation(.easeOut(duration: 0.25), value: route)
        // Preserve the iPhone instrument's immersive surface, but leave iPad's
        // multitasking controls available for Split View and Stage Manager.
        .persistentSystemOverlays(systemOverlayVisibility)
        // The theme identity boundary: every `Color.reading*` accessor resolves
        // the live theme at render time, so keying the whole surface on it turns
        // a theme change into one instant, everywhere-at-once repaint.
        .id(viewModel.theme)
        // Settings is presented ONCE here, deliberately *outside* the theme
        // boundary above, so flipping through themes never tears the sheet down —
        // the surface behind repaints live while the picker stays in hand.
        .sheet(isPresented: Binding(get: { viewModel.showingSettings },
                                    set: { viewModel.showingSettings = $0 }),
               onDismiss: { viewModel.overlayDismissed() }) {
            SettingsView(viewModel: viewModel)
        }
        .sheet(isPresented: Binding(
            get: { viewModel.documentAudioPlayer.isPresented },
            set: { viewModel.documentAudioPlayer.isPresented = $0 }
        )) {
            DocumentAudioPlayerView(player: viewModel.documentAudioPlayer)
        }
        .fullScreenCover(isPresented: Binding(
            get: { pdfImporter.isPresented },
            set: { if !$0 { pdfImporter.requestClose() } }
        ), onDismiss: {
            viewModel.overlayDismissed()
        }) {
            PDFImportFlowView(
                coordinator: pdfImporter,
                defaultWPM: viewModel.defaultWpm)
                .interactiveDismissDisabled()
        }
        .onChange(of: pdfImporter.finishedDocumentID) { _, documentID in
            guard let documentID else { return }
            viewModel.pdfImportFinished(documentID: documentID)
            pdfImporter.acknowledgeFinishedDocument()
        }
    }

    private var screenTransition: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.98))
    }

    private var systemOverlayVisibility: Visibility {
        UIDevice.current.userInterfaceIdiom == .pad ? .automatic : .hidden
    }
}
