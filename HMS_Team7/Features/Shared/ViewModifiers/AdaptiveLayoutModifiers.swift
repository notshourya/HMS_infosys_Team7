//
//  AdaptiveLayoutModifiers.swift
//  HMS
//
//  Hospital Management System — iPad & Multi-Window Layout Adaptations
//  Phase 6: Responsive helpers that adapt UI density and grid columns
//  based on horizontal size class and dynamic type.
//

import SwiftUI

// MARK: - Adaptive Grid Helper

/// Returns a column layout appropriate for the current size class.
struct AdaptiveGrid {
    /// Compact = 2 columns, Regular = 3 columns (kpi cards, stat pills, etc.)
    static func kpiColumns(sizeClass: UserInterfaceSizeClass?) -> [GridItem] {
        let count = sizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    /// Compact = 1 column, Regular = 2 columns (list cards, department rows)
    static func listColumns(sizeClass: UserInterfaceSizeClass?) -> [GridItem] {
        let count = sizeClass == .regular ? 2 : 1
        return Array(repeating: GridItem(.flexible(), spacing: 14), count: count)
    }

    /// For dashboards: Compact = 2, Regular = 4 columns
    static func dashboardColumns(sizeClass: UserInterfaceSizeClass?) -> [GridItem] {
        let count = sizeClass == .regular ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }
}

// MARK: - Readable Width Modifier

/// Constrains content width for readability on large screens (iPad / landscape).
struct ReadableWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var maxWidth: CGFloat

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity) // center within parent
        } else {
            content
        }
    }
}

extension View {
    /// Limits content width on iPad / regular-width environments for readability.
    func readableWidth(_ maxWidth: CGFloat = 700) -> some View {
        modifier(ReadableWidthModifier(maxWidth: maxWidth))
    }
}

// MARK: - Adaptive Horizontal Padding

struct AdaptivePaddingModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var compact: CGFloat
    var regular: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, sizeClass == .regular ? regular : compact)
    }
}

extension View {
    /// Applies tighter padding on iPhone, wider on iPad.
    func adaptivePadding(compact: CGFloat = 20, regular: CGFloat = 40) -> some View {
        modifier(AdaptivePaddingModifier(compact: compact, regular: regular))
    }
}

// MARK: - Adaptive Detail Sheet

/// On iPhone presents as a sheet; on iPad as a popover or inspector.
struct AdaptiveDetailModifier<Detail: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var isPresented: Bool
    @ViewBuilder var detail: () -> Detail

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .inspector(isPresented: $isPresented) {
                    detail()
                        .inspectorColumnWidth(min: 320, ideal: 400, max: 500)
                }
        } else {
            content
                .sheet(isPresented: $isPresented) {
                    detail()
                }
        }
    }
}

extension View {
    /// On compact: sheet. On regular (iPad): inspector pane.
    func adaptiveDetail<D: View>(isPresented: Binding<Bool>, @ViewBuilder detail: @escaping () -> D) -> some View {
        modifier(AdaptiveDetailModifier(isPresented: isPresented, detail: detail))
    }
}

// MARK: - Conditional Two-Column Layout

/// Displays content side-by-side on iPad, stacked on iPhone.
struct TwoColumnAdaptiveView<Leading: View, Trailing: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        if sizeClass == .regular {
            HStack(alignment: .top, spacing: 20) {
                leading()
                    .frame(maxWidth: .infinity)
                trailing()
                    .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 20) {
                leading()
                trailing()
            }
        }
    }
}

// MARK: - Environment Key for Device Idiom

private struct IsIPadKey: EnvironmentKey {
    static let defaultValue: Bool = UIDevice.current.userInterfaceIdiom == .pad
}

extension EnvironmentValues {
    var isIPad: Bool {
        get { self[IsIPadKey.self] }
        set { self[IsIPadKey.self] = newValue }
    }
}
