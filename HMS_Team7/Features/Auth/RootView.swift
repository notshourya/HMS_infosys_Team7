//
//  RootView.swift
//  HMS
//
//  Hospital Management System — Role-Based Root Router
//

import SwiftUI

struct RootView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var dataStore: HMSDataStore

    @State private var selectedRole: UserRole = .patient

    var body: some View {
        Group {
            if let token = auth.pendingInviteToken {
                SetPasswordView(accessToken: token) {
                    auth.pendingInviteToken = nil
                }
                .transition(.opacity)

            } else if auth.isSigningOut {
                SignOutLoadingView()
                    .transition(.opacity)

            } else if auth.isAuthenticating {
                PostAuthLoadingView()
                    .transition(.opacity)

            } else if auth.isAuthenticated {
                switch auth.userRole {
                case .patient:
                    PatientContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .doctor:
                    DoctorContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .nurse:
                    DoctorContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .admin:
                    AdminContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .labStaff:
                    LabContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .pharmacyStaff:
                    PharmacyContentView()
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }

            } else {
                NavigationStack {
                    WelcomeView(selectedRole: $selectedRole)
                }
                .fullScreenCover(item: $auth.requestedAuthState) { _ in
                    AuthSheetContainerView(selectedRole: $selectedRole)
                }
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: auth.pendingInviteToken != nil)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: auth.isAuthenticated)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: auth.isSigningOut)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: auth.isAuthenticating)
    }
}

#Preview {
    RootView()
        .environmentObject(AuthService())
        .environmentObject(HMSDataStore())
}
