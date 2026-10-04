import SwiftData
import SwiftUI

struct CirclesListView: View {
    @Query(sort: \CircleGroup.name, order: .forward) private var circles: [CircleGroup]
    @State private var showingForm = false

    var body: some View {
        NavigationStack {
            Group {
                if circles.isEmpty {
                    EmptyStateView(
                        systemImage: "person.3.fill",
                        title: "No circles yet",
                        subtitle: "Create your first circle — family, party crew, work friends."
                    )
                } else {
                    List(circles) { circle in
                        NavigationLink(value: circle) {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(Color(hex: circle.colorHex))
                                    .frame(width: 44, height: 44)
                                    .overlay {
                                        Text(String(circle.name.prefix(1)).uppercased())
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(circle.name)
                                        .font(.headline)
                                    Text("\(circle.members.count) members")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Circles")
            .navigationDestination(for: CircleGroup.self) { circle in
                CircleDetailView(circle: circle)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingForm = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingForm) {
                NavigationStack {
                    CircleFormView()
                }
            }
        }
    }
}

#Preview {
    CirclesListView()
        .modelContainer(PreviewHelper.container())
}
