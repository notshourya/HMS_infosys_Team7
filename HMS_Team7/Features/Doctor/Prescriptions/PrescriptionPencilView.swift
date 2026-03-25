//
//  PrescriptionPencilView.swift
//  HMS
//
//  Doctor writes the prescription by hand (Apple Pencil or finger).
//  Canvas is rendered to UIImage and sent directly to Gemini Vision.
//

import SwiftUI
import Combine
import PencilKit

// MARK: - Canvas State

final class PencilCanvasState: ObservableObject {
    let canvas = PKCanvasView()
    let picker = PKToolPicker()
    @Published var hasStrokes: Bool = false
}

// MARK: - Main View

struct PrescriptionPencilView: View {

    let onImageReady: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = PencilCanvasState()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.white.ignoresSafeArea()
                PKCanvasViewRepresentable(state: state)
                    .ignoresSafeArea(edges: .bottom)

                if !state.hasStrokes {
                    VStack(spacing: 12) {
                        Image(systemName: "pencil.and.scribble")
                            .font(.system(size: 52))
                            .foregroundStyle(Color.gray.opacity(0.22))
                        Text("Write the prescription here")
                            .font(.subheadline)
                            .foregroundStyle(Color.gray.opacity(0.32))
                        Text("Use Apple Pencil or your finger")
                            .font(.caption)
                            .foregroundStyle(Color.gray.opacity(0.25))
                    }
                    .allowsHitTesting(false)
                }
            }
            .navigationTitle("Write Prescription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Cancel", role: .destructive) { dismiss() }

                    Button {
                        state.canvas.undoManager?.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(!state.hasStrokes)

                    Button {
                        state.canvas.undoManager?.redo()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        withAnimation { state.canvas.drawing = PKDrawing() }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .disabled(!state.hasStrokes)

                    Button {
                        onImageReady(renderCanvas())
                        dismiss()
                    } label: {
                        Label("Analyse", systemImage: "sparkles")
                            .font(.subheadline.bold())
                    }
                    .disabled(!state.hasStrokes)
                    .tint(.teal)
                }
            }
        }
    }

    private func renderCanvas() -> UIImage {
        let bounds = state.canvas.bounds.isEmpty
            ? CGRect(x: 0, y: 0, width: 390, height: 700)
            : state.canvas.bounds
        let renderer = UIGraphicsImageRenderer(bounds: bounds)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(bounds)
            state.canvas.drawing.image(from: bounds, scale: (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.scale ?? 2).draw(in: bounds)
        }
    }
}

// MARK: - PKCanvasView Bridge

struct PKCanvasViewRepresentable: UIViewRepresentable {

    @ObservedObject var state: PencilCanvasState

    func makeCoordinator() -> Coordinator { Coordinator(state) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = state.canvas
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .white
        canvas.isOpaque = true
        canvas.delegate = context.coordinator

        state.picker.setVisible(true, forFirstResponder: canvas)
        state.picker.addObserver(canvas)
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)

        DispatchQueue.main.async { canvas.becomeFirstResponder() }
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        private let state: PencilCanvasState
        init(_ state: PencilCanvasState) { self.state = state }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            DispatchQueue.main.async {
                self.state.hasStrokes = !canvasView.drawing.strokes.isEmpty
            }
        }
    }
}
