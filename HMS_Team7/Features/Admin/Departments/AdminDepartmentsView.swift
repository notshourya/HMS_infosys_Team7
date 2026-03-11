//
//  AdminDepartmentsView.swift
//  HMS
//
//  Hospital Management System — Admin Departments View
//

import SwiftUI

struct AdminDepartmentsView: View {
    @EnvironmentObject var dataStore: HMSDataStore

    private let accentColor: Color = .red

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Array(dataStore.departments.enumerated()), id: \.element.id) { index, dept in
                        HStack(spacing: 14) {
                            Image(systemName: "building.2.fill")
                                .font(.title3)
                                .foregroundStyle(.purple.gradient)
                                .frame(width: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(dept.name)
                                    .font(.headline)
                                if let desc = dept.description {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .glassCard()
                        .padding(.horizontal, 20)
                        .animateOnAppear(delay: Double(index) * 0.05)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.top, 10)
            }
            .background {
                RadialGradient(
                    colors: [accentColor.opacity(0.12), Color(.systemGroupedBackground)],
                    center: .top,
                    startRadius: 10,
                    endRadius: 1000
                )
                .ignoresSafeArea()
            }
            .navigationTitle("Departments")
        }
    }
}

#Preview {
    AdminDepartmentsView()
        .environmentObject(HMSDataStore())
}
