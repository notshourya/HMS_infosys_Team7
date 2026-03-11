# Sprint 1 - Backlog to Module Map

This map ties Sprint 1 stories to concrete code areas so implementation can be parallelized safely.

## Patient
- `SCRUM-23` Search doctors by specialty
  - `Features/Patient/Search/PatientSearchView.swift`
  - `Features/Patient/Search/DoctorProfileView.swift`
- `SCRUM-24` Book appointment
  - `Features/Patient/Appointments/AppointmentBookingView.swift`
- `SCRUM-25` View upcoming appointments
  - `Features/Patient/Appointments/PatientAppointmentsView.swift`
  - `Features/Patient/Dashboard/PatientDashboardView.swift`
- `SCRUM-27` Cancel appointment
  - `Features/Patient/Dashboard/PatientDashboardView.swift` (`AppointmentDetailSheet`)
- `SCRUM-28` Reschedule appointment
  - `Features/Patient/Dashboard/PatientDashboardView.swift` (`AppointmentDetailSheet`)
  - `Features/Patient/Appointments/AppointmentBookingView.swift` (reschedule path)
- `SCRUM-82` Patient login
  - `Features/Auth/LoginView.swift`
  - `Features/Auth/AuthSheetContainerView.swift`
  - `Core/Services/AuthService.swift`

## Doctor
- `SCRUM-38` View daily appointment schedule
  - `Features/Doctor/Schedule/DoctorScheduleView.swift`
- `SCRUM-39` View upcoming appointments
  - `Features/Doctor/Appointments/DoctorAppointmentsView.swift`
  - `Features/Doctor/Dashboard/DoctorDashboardView.swift`

## Admin
- `SCRUM-53` Add new staff members
  - `Features/Admin/StaffManagement/AdminStaffManagementView.swift`
  - `Core/Models/SupabaseModels.swift` (`StaffManagement`)
  - `Core/Services/SupabaseService.swift` (`createStaffEntry`)
- `SCRUM-56` Create hospital departments
  - `Features/Admin/Departments/AdminDepartmentsView.swift`
  - `Core/Models/SupabaseModels.swift` (`Department`)
  - `Core/Services/SupabaseService.swift` (`fetch/create/update department` needed)
- `SCRUM-58` Assign doctors/staff to departments
  - `Features/Admin/StaffManagement/AdminStaffManagementView.swift`
  - `Core/Models/SupabaseModels.swift` (`HMSDoctor.departmentId`, `StaffManagement.departmentId`)
  - `Core/Services/SupabaseService.swift` (assignment/update APIs)
- `SCRUM-83` Admin login
  - `Features/Auth/LoginView.swift`
  - `Core/Services/AuthService.swift`

## Staff
- `SCRUM-84` Staff login
  - `Features/Auth/LoginView.swift`
  - `Core/Services/AuthService.swift`

## Dependency Hotspots
- Authentication and role routing
  - `Features/Auth/RootView.swift`
  - `Core/Services/AuthService.swift`
- Shared data source
  - `Core/Services/HMSDataStore.swift`
  - `Core/Services/SupabaseService.swift`

## Sprint 1 Engineering Order
1. Stabilize auth + role routing (`82`, `83`, `84`).
2. Complete patient appointment/search flow (`23`, `24`, `25`, `27`, `28`).
3. Complete doctor schedule/upcoming views (`38`, `39`).
4. Complete admin staff/department management (`53`, `56`, `58`).
