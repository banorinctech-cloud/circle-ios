import SwiftData
import SwiftUI

struct CreateEventView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var supabase: SupabaseService
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]

    @State private var viewModel = CreateEventViewModel()
    @State private var showingError = false

    var body: some View {
        Form {
            Section("Event") {
                TextField("Title", text: $viewModel.title)
                TextField("Details (optional)", text: $viewModel.details, axis: .vertical)
            }

            Section("When") {
                DatePicker("Starts", selection: $viewModel.startsAt)
                DatePicker("Ends", selection: $viewModel.endsAt)
                Picker("Repeats", selection: $viewModel.recurrence) {
                    ForEach(Recurrence.allCases) { recurrence in
                        Text(recurrence.label).tag(recurrence)
                    }
                }
            }

            Section("Where") {
                TextField("Location name", text: $viewModel.locationName)
                HStack {
                    TextField("Latitude (optional)", text: $viewModel.latitudeText)
                        .keyboardType(.decimalPad)
                    TextField("Longitude (optional)", text: $viewModel.longitudeText)
                        .keyboardType(.decimalPad)
                }
                .font(.subheadline)
                Text("Coordinates enable location check-in at the venue.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Invite") {
                if circles.isEmpty {
                    Text("Create a circle first to invite people.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(circles) { circle in
                        Toggle(isOn: Binding(
                            get: { viewModel.selectedCircleIDs.contains(circle.id) },
                            set: { isOn in
                                if isOn {
                                    viewModel.selectedCircleIDs.insert(circle.id)
                                } else {
                                    viewModel.selectedCircleIDs.remove(circle.id)
                                }
                            }
                        )) {
                            HStack {
                                Circle()
                                    .fill(Color(hex: circle.colorHex))
                                    .frame(width: 28, height: 28)
                                Text(circle.name)
                            }
                        }
                    }
                }
            }

            Section("Options") {
                Toggle("Allow plus-ones", isOn: $viewModel.plusOnesAllowed)
            }
        }
        .navigationTitle("New Event")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") { create() }
                    .disabled(!viewModel.isValid)
            }
        }
        .alert("Couldn't create event", isPresented: $showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "Something went wrong.")
        }
    }

    private func create() {
        if let event = viewModel.save(context: modelContext) {
            // Record the creator locally: the manage-event gate
            // (canManageEvent) needs it, and the server row gets
            // created_by from syncEvent. Without this the creator
            // couldn't delete their own event until the next pull.
            event.createdBy = supabase.myUserId
            try? modelContext.save()
            dismiss()
            Task { await supabase.syncEvent(event) }
        } else {
            showingError = true
        }
    }
}
