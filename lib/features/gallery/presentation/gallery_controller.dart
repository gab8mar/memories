import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryState {
  const GalleryState({
    this.items = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.page = 0,
    this.album,
    this.error,
  });

  final List<AssetEntity> items;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final int page;
  final AssetPathEntity? album;
  final String? error;

  GalleryState copyWith({
    List<AssetEntity>? items,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? page,
    AssetPathEntity? album,
    String? error,
    bool clearError = false,
  }) {
    return GalleryState(
      items: items ?? this.items,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      page: page ?? this.page,
      album: album ?? this.album,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class GalleryController extends Notifier<GalleryState> {
  bool _initialized = false;

  @override
  GalleryState build() {
    if (!_initialized) {
      _initialized = true;
      Future.microtask(_loadInitial);
    }
    return const GalleryState(isLoading: true);
  }

  GalleryRepository get _repo => ref.read(galleryRepositoryProvider);

  Future<void> _loadInitial() async {
    try {
      final album = await _repo.getAllMediaAlbum();
      if (album == null) {
        state = const GalleryState(isLoading: false, hasMore: false);
        return;
      }
      final fetched = await _repo.fetchPage(album, page: 0);
      state = GalleryState(
        items: fetched,
        isLoading: false,
        hasMore: fetched.length == GalleryRepository.defaultPageSize,
        page: 0,
        album: album,
      );
    } catch (e) {
      state = GalleryState(
        isLoading: false,
        hasMore: false,
        error: '$e',
      );
    }
  }

  Future<void> refresh() async {
    try {
      final album = await _repo.getAllMediaAlbum();
      if (album == null) {
        state = const GalleryState(isLoading: false, hasMore: false);
        return;
      }
      final fetched = await _repo.fetchPage(album, page: 0);
      state = GalleryState(
        items: fetched,
        isLoading: false,
        hasMore: fetched.length == GalleryRepository.defaultPageSize,
        page: 0,
        album: album,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: '$e');
    }
  }

  Future<void> loadMore() async {
    final album = state.album;
    if (state.isLoading ||
        state.isLoadingMore ||
        !state.hasMore ||
        album == null) {
      return;
    }

    state = state.copyWith(isLoadingMore: true, clearError: true);
    final nextPage = state.page + 1;
    try {
      final fetched = await _repo.fetchPage(album, page: nextPage);
      final existingIds = state.items.map((e) => e.id).toSet();
      final uniqueNew =
          fetched.where((e) => !existingIds.contains(e.id)).toList();

      state = state.copyWith(
        items: [...state.items, ...uniqueNew],
        isLoadingMore: false,
        hasMore: fetched.length == GalleryRepository.defaultPageSize,
        page: nextPage,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: '$e');
    }
  }
}

final galleryControllerProvider =
    NotifierProvider<GalleryController, GalleryState>(GalleryController.new);
