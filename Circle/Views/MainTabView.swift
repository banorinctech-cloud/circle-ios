import SwiftUI
import SwiftData

struct MainTabView: View {
    @State private var selectedTab = 0
    @State private var showingCreate = false
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var supabase: SupabaseService

    var body: some View {
        TabView(selection: $selectedTab) {
            CirclesListView()
                .tabItem { Label("Circles", systemImage: "person.3.fill") }
                .tag(0)

            EventsListView()
                .tabItem { Label("Events", systemImage: "calendar") }
                .tag(1)

            // Center action tab: opens the create-event sheet instead of navigating.
            Color.clear
                .tabItem { Label("Create", systemImage: "plus.circle.fill") }
                .tag(2)

            ChatListView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(3)

            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                .tag(4)
        }
        .onChange(of: selectedTab) { oldValue, newValue in
            if newValue == 2 {
                showingCreate = true
                selectedTab = oldValue
            }
        }
        .sheet(isPresented: $showingCreate) {
            NavigationStack {
                CreateEventView()
            }
        }
        .task {
            SeedData.seedIfNeeded(modelContext)
        }
        .alert("Circle", isPresented: Binding(
            get: { supabase.joinNotice != nil },
            set: { if !$0 { supabase.joinNotice = nil } }
        )) {
            Button("OK") { supabase.joinNotice = nil }
        } message: {
            if let notice = supabase.joinNotice {
                Text(notice)
            }
        }
    }
}

#Preview {
    MainTabView()
        .modelContainer(PreviewHelper.container())
        .environmentObject(MainActor.assumeIsolated { SupabaseService.shared })
}
