//
//  PPAdoptListingPhotos.swift
//  PurePetsPro
//

import SwiftUI
import PhotosUI

struct PPAdoptPhoto: Identifiable, Equatable {
    let id: String
    let assetID: String?
    let url: URL?
    let data: Data?
    let preview: UIImage?

    init(assetID: String, url: String) {
        id = assetID
        self.assetID = assetID
        self.url = url.hasPrefix("https://") ? URL(string: url) : nil
        data = nil
        preview = nil
    }

    init(data: Data, preview: UIImage) {
        id = UUID().uuidString
        assetID = nil
        url = nil
        self.data = data
        self.preview = preview
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct PPAdoptPortrait: View {
    let photo: PPAdoptPhoto?
    var radius: CGFloat = 20

    var body: some View {
        AdminSurface.background
            .overlay {
                if let preview = photo?.preview {
                    Image(uiImage: preview).resizable().scaledToFill()
                } else if let url = photo?.url {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        case .empty: ProgressView()
                        default: placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: "pawprint.fill").font(.title2).foregroundStyle(Color.adoptionInk)
    }
}

struct PPAdoptListingPhotos: View {
    @Binding var photos: [PPAdoptPhoto]
    @Binding var loading: Bool
    let expanded: Bool
    let open: (String) -> Void
    @Binding var selectedID: String?
    @State private var pickerOpen = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var previous: [PPAdoptPhoto]?
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selection: Int {
        photos.firstIndex { $0.id == selectedID } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if photos.isEmpty {
                addPhoto(large: true)
                    .frame(minHeight: 168)
            } else if expanded {
                gallery
            } else {
                collage
            }

            if loading {
                ProgressView(adoptText("preparing")).tint(.adoptionInk)
            }
            if failed {
                Label(adoptText("photoError"), systemImage: "exclamationmark.circle")
                    .foregroundStyle(Color.adoptionInk)
            }
            if let previous {
                Button {
                    photos = previous
                    selectedID = photos.first?.id
                    self.previous = nil
                } label: {
                    Label(adoptText("undo"), systemImage: "arrow.uturn.backward").frame(minHeight: 44)
                }
                .foregroundStyle(Color.adoptionInk)
            }
        }
        .font(PPBrandFont.medium(17))
        .buttonStyle(.plain)
        .disabled(loading)
        .photosPicker(isPresented: $pickerOpen, selection: $picks, maxSelectionCount: max(1, 8 - photos.count),
                      selectionBehavior: .ordered, matching: .images)
        .task(id: picks) { await readPhotos(picks) }
    }

    private var collage: some View {
        HStack(spacing: 8) {
            Button { if let cover = photos.first { open(cover.id) } } label: {
                PPAdoptPortrait(photo: photos.first, radius: 23)
                    .overlay(alignment: .bottomLeading) { coverBadge }
            }
            .accessibilityLabel(adoptText("managePhotos"))
            .accessibilityValue(countLabel)
            VStack(spacing: 8) {
                ForEach(Array(photos.dropFirst().prefix(2).enumerated()), id: \.element.id) { offset, photo in
                    Button { open(photo.id) } label: {
                        PPAdoptPortrait(photo: photo, radius: 14)
                            .overlay {
                                if photos.count > 3 && offset == 1 {
                                    Color.black.opacity(0.45)
                                    Text("+\(photos.count - 3)").foregroundStyle(.white)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityLabel(String(format: adoptText("photoNumber"), offset + 2))
                    .accessibilityHint(adoptText("managePhotos"))
                }
                if photos.count < 8 { addPhoto(large: false) }
            }
            .frame(width: 88)
        }
        .frame(height: 264)
    }

    private var coverBadge: some View {
        Label(adoptText("cover"), systemImage: "photo.stack")
            .font(PPBrandFont.bold(16, relativeTo: .caption))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.black.opacity(0.66), in: Capsule())
            .padding(12)
    }

    private var countLabel: String { String(format: adoptText("photoCount"), photos.count) }

    private func addPhoto(large: Bool) -> some View {
        Button {
            failed = false
            pickerOpen = true
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "photo.badge.plus").font(large ? .title : .title2)
                if large {
                    Text(adoptText("addPhotos")).font(PPBrandFont.bold(22))
                    Text(adoptText("photoRange")).font(PPBrandFont.medium(16, relativeTo: .caption))
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            .foregroundStyle(Color.adoptionInk)
            .background(Color.adoptionInk.opacity(0.07))
            .clipShape(RoundedRectangle(cornerRadius: large ? 22 : 14))
            .overlay {
                RoundedRectangle(cornerRadius: large ? 22 : 14)
                    .stroke(Color.adoptionInk.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }
        .accessibilityLabel(adoptText("addPhotos"))
    }

    @ViewBuilder private var gallery: some View {
        let index = selection
        PPAdoptPortrait(photo: photos[index], radius: 24)
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .bottomLeading) { if index == 0 { coverBadge } }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 10)], spacing: 10) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { position, photo in
                Button { selectedID = photo.id } label: {
                    PPAdoptPortrait(photo: photo, radius: 12)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(alignment: .topTrailing) {
                            if position == 0 {
                                Image(systemName: "star.fill").font(.caption).padding(6)
                                    .foregroundStyle(.white).background(AdminSurface.primary, in: Circle()).padding(4)
                            }
                        }
                        .padding(4)
                        .overlay {
                            if position == index {
                                RoundedRectangle(cornerRadius: 15).stroke(Color.adoptionInk, lineWidth: 2)
                            }
                        }
                }
                .accessibilityLabel(String(format: adoptText(position == 0 ? "coverNumber" : "photoNumber"), position + 1))
                .accessibilityAddTraits(position == index ? .isSelected : [])
            }
            if photos.count < 8 { addPhoto(large: false).aspectRatio(1, contentMode: .fit) }
        }
        Text(countLabel).foregroundStyle(AdminSurface.secondaryText)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 20))
        layout {
            Button(role: .destructive) {
                guard photos.indices.contains(index) else { return }
                previous = photos
                photos.remove(at: index)
                selectedID = photos.first?.id
            } label: {
                Label(adoptText("removePhoto"), systemImage: "trash").frame(minHeight: 44)
            }
            if index != 0 {
                Button {
                    guard photos.indices.contains(index) else { return }
                    previous = photos
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        let chosen = photos.remove(at: index)
                        photos.insert(chosen, at: 0)
                        selectedID = chosen.id
                    }
                } label: {
                    Label(adoptText("setCover"), systemImage: "star").frame(minHeight: 44)
                }
                .foregroundStyle(Color.adoptionInk)
            }
        }
    }

    private func readPhotos(_ batch: [PhotosPickerItem]) async {
        guard !batch.isEmpty else { return }
        loading = true
        failed = false
        defer {
            if picks == batch {
                loading = false
                picks = []
            }
        }
        var additions: [PPAdoptPhoto] = []
        for item in batch.prefix(max(0, 8 - photos.count)) {
            do {
                try Task.checkCancellation()
                guard let data = try await item.loadTransferable(type: Data.self) else { throw PPOrgError.photo }
                let imageData = try await PPAdoptProStore.preparedPhoto(data)
                let previewData = try await PPAdoptProStore.preparedPhoto(imageData, maximumPixels: 840)
                guard let preview = UIImage(data: previewData) else { throw PPOrgError.photo }
                additions.append(PPAdoptPhoto(data: imageData, preview: preview))
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        guard !Task.isCancelled, picks == batch else { return }
        if failed { UIAccessibility.post(notification: .announcement, argument: adoptText("photoError")) }
        guard let first = additions.first else { return }
        previous = nil
        photos += additions
        selectedID = first.id
    }
}
