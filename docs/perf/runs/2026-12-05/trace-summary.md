# Trace summary: docs/perf/runs/2026-12-05/run.trace

873 benchmark steps found in the signposts. Main thread only, times in ms.

## view: 15965 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 792 | 5 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 688 | 4 | `static PageTint.mix(_:into:amount:)` |
| 688 | 4 | `specialized static PageTint.mix(_:into:amount:)` |
| 688 | 4 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 561 | 4 | `NotesHost.updateNSView(_:context:)` |
| 449 | 3 | `BoardController.update(_:base:selectedItemID:)` |
| 420 | 3 | `specialized BoardColumn.tableView(_:heightOfRow:)` |
| 420 | 3 | `BoardColumn.tableView(_:heightOfRow:)` |
| 420 | 3 | `@objc BoardColumn.tableView(_:heightOfRow:)` |
| 418 | 3 | `BoardController.layout(of:)` |
| 408 | 3 | `static NoteCard.layout(_:fields:fieldStyle:width:cover:compact:showsContent:measures:)` |
| 399 | 2 | `CardMeasures.lines(of:width:compact:withExcerpt:)` |
| 392 | 2 | `BoardColumn.scrollToTop()` |
| 388 | 2 | `static CellDrawing.lines(of:font:width:limit:)` |
| 388 | 2 | `specialized static CellDrawing.lines(of:font:width:limit:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 1475 | 9 | `objc_msgSend` |
| 445 | 3 | `<deduplicated_symbol>` |
| 274 | 2 | `mach_msg2_trap` |
| 243 | 2 | `NSViewGetTransformToAncestor` |
| 186 | 1 | `_platform_memmove` |
| 186 | 1 | `swift_release` |
| 168 | 1 | `__kdebug_trace64` |
| 141 | 1 | `_xzm_xzone_malloc_tiny` |
| 141 | 1 | `_xzm_free_main` |
| 136 | 1 | `swift_retain` |
| 126 | 1 | `__CF_IS_OBJC` |
| 111 | 1 | `AG::Graph::UpdateStack::update()` |
| 106 | 1 | `__CFStringEqual` |
| 105 | 1 | `objc_release` |
| 100 | 1 | `swift::RefCounts<swift::RefCountBitsT<(swift::RefCountInlinedness)1>>::incrementSlow(swift::RefCountBitsT<(swift::RefCountInlinedness)1>, unsigned int)` |

## note: 2813 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 542 | 19 | `static MarkdownStyler.style(_:lines:)` |
| 481 | 17 | `static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 282 | 10 | `thunk for @escaping @callee_guaranteed (@guaranteed NSTextCheckingResult?, @unowned NSMatchingFlags, @unowned UnsafeMutablePointer<ObjCBool>) -> ()` |
| 200 | 7 | `@objc MarkdownTextView.setFrameSize(_:)` |
| 200 | 7 | `MarkdownTextView.setFrameSize(_:)` |
| 194 | 7 | `MarkdownEditor.makeNSView(context:)` |
| 112 | 4 | `partial apply for closure #11 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 112 | 4 | `closure #11 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 103 | 4 | `MarkdownEditor.updateNSView(_:context:)` |
| 100 | 4 | `MarkdownEditor.Coordinator.textViewDidChangeSelection(_:)` |
| 100 | 4 | `@objc MarkdownEditor.Coordinator.textDidChange(_:)` |
| 97 | 3 | `partial apply for closure #6 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 87 | 3 | `syntax #1 (_:) in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 86 | 3 | `closure #1 in CodeHighlighter.runs(for:language:)` |
| 86 | 3 | `MarkdownTextView.codeHighlighted()` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 343 | 12 | `objc_msgSend` |
| 113 | 4 | `NSBitSetFindNext` |
| 74 | 3 | `_platform_memmove` |
| 46 | 2 | `<deduplicated_symbol>` |
| 42 | 1 | `icu::RegexMatcher::find(UErrorCode&)` |
| 33 | 1 | `_xzm_free_main` |
| 33 | 1 | `_engineVar_addForVariableIfNeeded` |
| 31 | 1 | `objc_release` |
| 27 | 1 | `CFStringFindWithOptionsAndLocale` |
| 26 | 1 | `vars_index_with_insert` |
| 24 | 1 | `_xzm_xzone_malloc_tiny` |
| 20 | 1 | `_NSGetBoolAppConfig` |
| 20 | 1 | `-[NSISEngine tryToAddConstraintWithMarker:expression:mutuallyExclusiveConstraints:]` |
| 19 | 1 | `objc_retain` |
| 19 | 1 | `NSISLinExpIncrementConstant` |

## base: 2730 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 139 | 5 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 116 | 4 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 116 | 4 | `static PageTint.mix(_:into:amount:)` |
| 116 | 4 | `specialized static PageTint.mix(_:into:amount:)` |
| 87 | 3 | `@objc ViewsToolbarView.tick(_:)` |
| 86 | 3 | `ViewsToolbarView.tick(_:)` |
| 68 | 2 | `ViewsToolbarView.apply()` |
| 45 | 2 | `NotesHost.updateNSView(_:context:)` |
| 42 | 2 | `@objc GridCell.draw(_:)` |
| 42 | 2 | `GridCell.draw(_:)` |
| 42 | 2 | `specialized GridCell.draw(_:)` |
| 41 | 2 | `@objc NotesContainer.isFlipped.getter` |
| 36 | 1 | `@objc GridRowView.isFlipped.getter` |
| 30 | 1 | `static CellDrawing.text(_:font:color:x:midY:maxX:struckThrough:)` |
| 24 | 1 | `NSAppearance.isDark.getter` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 249 | 9 | `objc_msgSend` |
| 57 | 2 | `mach_msg2_trap` |
| 50 | 2 | `<deduplicated_symbol>` |
| 41 | 2 | `__kdebug_trace64` |
| 30 | 1 | `_xzm_free_main` |
| 29 | 1 | `_xzm_xzone_malloc_tiny` |
| 27 | 1 | `NSViewGetTransformToAncestor` |
| 25 | 1 | `NSBitSetFindNext` |
| 24 | 1 | `_platform_memmove` |
| 22 | 1 | `objc_autorelease` |
| 21 | 1 | `swift_release` |
| 21 | 1 | `__CF_IS_OBJC` |
| 20 | 1 | `_engineVar_addForVariableIfNeeded` |
| 19 | 1 | `AutoreleasePoolPage::add(objc_object*)` |
| 19 | 1 | `objc_retain` |

## vault open and rest: 2393 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 213 | 9 | `closure #3 in VaultWindowRoot.body.getter` |
| 213 | 9 | `Vaults.start()` |
| 127 | 5 | `MarkdownTextView.layoutTables(nearScreenOnly:)` |
| 125 | 5 | `closure #2 in MarkdownTextView.layoutTables(nearScreenOnly:)` |
| 81 | 3 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 66 | 3 | `static PageTint.mix(_:into:amount:)` |
| 66 | 3 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 65 | 3 | `specialized static PageTint.mix(_:into:amount:)` |
| 47 | 2 | `@objc ChecklistRowView.drawBackground(in:)` |
| 47 | 2 | `ChecklistRowView.drawBackground(in:)` |
| 46 | 2 | `thunk for @escaping @callee_guaranteed (@guaranteed CFRunLoopObserverRef?, @unowned CFRunLoopActivity) -> ()` |
| 42 | 2 | `@objc GridCell.draw(_:)` |
| 42 | 2 | `ChecklistController.draw(row:in:)` |
| 41 | 2 | `GridCell.draw(_:)` |
| 41 | 2 | `specialized GridCell.draw(_:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 214 | 9 | `objc_msgSend` |
| 104 | 4 | `mach_msg2_trap` |
| 58 | 2 | `__kdebug_trace64` |
| 44 | 2 | `NSBitSetFindNext` |
| 42 | 2 | `<deduplicated_symbol>` |
| 31 | 1 | `CA::Layer::collect_animations_(double, double*, CA::Layer::CollectAnimationsData*)` |
| 25 | 1 | `CFStringFindWithOptionsAndLocale` |
| 25 | 1 | `_xzm_xzone_malloc_tiny` |
| 21 | 1 | `_xzm_free_main` |
| 20 | 1 | `__CF_IS_OBJC` |
| 19 | 1 | `-[NSAttributeDictionary objectForKey:]` |
| 17 | 1 | `_kernelrpc_mach_port_insert_member_trap` |
| 17 | 1 | `objc_autorelease` |
| 16 | 1 | `bool objc::DenseMapBase<objc::DenseMap<DisguisedPtr<objc_object>, objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::Objc` |
| 16 | 1 | `__write_nocancel` |

## scroll: 2232 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 471 | 21 | `closure #3 in VaultWindowRoot.body.getter` |
| 471 | 21 | `Vaults.start()` |
| 268 | 12 | `@objc ChecklistRowView.drawBackground(in:)` |
| 267 | 12 | `ChecklistRowView.drawBackground(in:)` |
| 239 | 11 | `ChecklistController.draw(row:in:)` |
| 233 | 10 | `ChecklistController.drawItem(_:isChecked:isHovered:in:view:)` |
| 165 | 7 | `@objc GridCell.draw(_:)` |
| 165 | 7 | `GridCell.draw(_:)` |
| 165 | 7 | `specialized GridCell.draw(_:)` |
| 157 | 7 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 153 | 7 | `static CardFields.drawList(_:fields:end:maxWidth:midY:model:images:dark:links:)` |
| 152 | 7 | `static CellDrawing.text(_:font:color:x:midY:maxX:struckThrough:)` |
| 136 | 6 | `specialized static PageTint.mix(_:into:amount:)` |
| 135 | 6 | `static PageTint.mix(_:into:amount:)` |
| 135 | 6 | `static PageTint.page(over:dark:isBoring:accent:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 192 | 9 | `objc_msgSend` |
| 66 | 3 | `mach_msg2_trap` |
| 53 | 2 | `__kdebug_trace64` |
| 29 | 1 | `__CFStringEqual` |
| 29 | 1 | `__CF_IS_OBJC` |
| 29 | 1 | `_xzm_xzone_malloc_tiny` |
| 29 | 1 | `<deduplicated_symbol>` |
| 24 | 1 | `objc_release` |
| 23 | 1 | `DplusDM` |
| 21 | 1 | `NSBitSetFindNext` |
| 20 | 1 | `_xzm_free_main` |
| 19 | 1 | `objc_retain` |
| 19 | 1 | `objc_autorelease` |
| 15 | 1 | `_platform_memset_pattern16` |
| 14 | 1 | `bool objc::DenseMapBase<objc::DenseMap<DisguisedPtr<objc_object>, objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::Objc` |

## close: 2028 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 53 | 3 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 41 | 2 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 41 | 2 | `static PageTint.mix(_:into:amount:)` |
| 41 | 2 | `specialized static PageTint.mix(_:into:amount:)` |
| 33 | 2 | `@objc ChecklistRowView.drawBackground(in:)` |
| 33 | 2 | `ChecklistRowView.drawBackground(in:)` |
| 30 | 1 | `ChecklistController.drawItem(_:isChecked:isHovered:in:view:)` |
| 30 | 1 | `ChecklistController.draw(row:in:)` |
| 15 | 1 | `static CardFields.drawList(_:fields:end:maxWidth:midY:model:images:dark:links:)` |
| 11 | 1 | `NSAppearance.isDark.getter` |
| 9 | 0 | `static CellDrawing.text(_:font:color:x:midY:maxX:struckThrough:)` |
| 9 | 0 | `static CardFields.pieces(of:_:showsUnsetCheckboxes:)` |
| 9 | 0 | `specialized Sequence.flatMap<A>(_:)` |
| 9 | 0 | `closure #1 in static CardFields.pieces(of:_:showsUnsetCheckboxes:)` |
| 9 | 0 | `specialized static CellDrawing.drawSymbol(_:size:weight:color:x:midY:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 308 | 15 | `objc_msgSend` |
| 129 | 6 | `NSBitSetFindNext` |
| 45 | 2 | `_engineVar_addForVariableIfNeeded` |
| 29 | 1 | `<deduplicated_symbol>` |
| 27 | 1 | `vars_index_with_insert` |
| 26 | 1 | `objc_release` |
| 24 | 1 | `_platform_memmove` |
| 22 | 1 | `-[NSLayoutAnchor _nearestAncestorLayoutItem]` |
| 22 | 1 | `objc_autorelease` |
| 21 | 1 | `_xzm_free_main` |
| 21 | 1 | `NSBitSetRemoveIndex` |
| 20 | 1 | `mach_msg2_trap` |
| 19 | 1 | `-[NSISEngine tryToAddConstraintWithMarker:expression:mutuallyExclusiveConstraints:]` |
| 18 | 1 | `_table_removeStorageBlockIfPossible` |
| 18 | 1 | `objc_retain` |

## home-base: 897 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 10 | 1 | `@objc BoardCanvas.isFlipped.getter` |
| 8 | 1 | `ViewsToolbarView.follow()` |
| 8 | 1 | `ViewsToolbarView.show(_:animated:)` |
| 8 | 1 | `closure #1 in closure #2 in implicit closure #1 in ViewsToolbarView.follow()` |
| 8 | 1 | `@objc NotesContainer.isFlipped.getter` |
| 7 | 1 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 7 | 1 | `ViewsToolbarView.apply()` |
| 7 | 1 | `@objc ViewsToolbarView.tick(_:)` |
| 7 | 1 | `ViewsToolbarView.tick(_:)` |
| 6 | 1 | `ChosenCapsule.setFrameSize(_:)` |
| 6 | 1 | `@objc ChosenCapsule.setFrameSize(_:)` |
| 5 | 1 | `@objc ViewsToolbarView.layout()` |
| 4 | 0 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 4 | 0 | `static PageTint.mix(_:into:amount:)` |
| 4 | 0 | `specialized static PageTint.mix(_:into:amount:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 82 | 9 | `objc_msgSend` |
| 27 | 3 | `<deduplicated_symbol>` |
| 22 | 2 | `_platform_memmove` |
| 15 | 2 | `_xzm_xzone_malloc_tiny` |
| 11 | 1 | `swift::MetadataCacheKey::operator==(swift::MetadataCacheKey const&) const` |
| 10 | 1 | `swift_release` |
| 10 | 1 | `AG::Graph::UpdateStack::update()` |
| 9 | 1 | `mach_msg2_trap` |
| 9 | 1 | `_findAnySubviewNeedingAutoLayoutEngine` |
| 8 | 1 | `AG::LayoutDescriptor::Compare::operator()(unsigned char const*, unsigned char const*, unsigned char const*, unsigned long, unsigned long, unsigned int)` |
| 8 | 1 | `AG::Graph::propagate_dirty(AG::AttributeID)` |
| 8 | 1 | `bool objc::DenseMapBase<objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::ObjcAssociation>, objc::DenseMapInfo<void cons` |
| 8 | 1 | `NSViewGetTransformToAncestor` |
| 7 | 1 | `swift_retain` |
| 7 | 1 | `bool objc::DenseMapBase<objc::DenseMap<DisguisedPtr<objc_object>, objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::Objc` |

## back-view: 894 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 20 | 2 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 16 | 2 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 16 | 2 | `static PageTint.mix(_:into:amount:)` |
| 16 | 2 | `specialized static PageTint.mix(_:into:amount:)` |
| 16 | 2 | `@objc ViewsToolbarView.tick(_:)` |
| 16 | 2 | `ViewsToolbarView.apply()` |
| 15 | 2 | `@objc NotesContainer.isFlipped.getter` |
| 15 | 2 | `ViewsToolbarView.tick(_:)` |
| 13 | 1 | `@objc ViewsToolbarView.updateTrackingAreas()` |
| 13 | 1 | `@objc BoardCanvas.isFlipped.getter` |
| 11 | 1 | `ViewSegment.layout()` |
| 9 | 1 | `@objc GridRowView.isFlipped.getter` |
| 7 | 1 | `_checkExpectedExecutor(_filenameStart:_filenameLength:_filenameIsASCII:_line:_executor:)` |
| 4 | 0 | `NotesHost.updateNSView(_:context:)` |
| 4 | 0 | `NSAppearance.isDark.getter` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 92 | 10 | `objc_msgSend` |
| 26 | 3 | `<deduplicated_symbol>` |
| 19 | 2 | `NSViewGetTransformToAncestor` |
| 14 | 2 | `swift_release` |
| 13 | 1 | `_platform_memmove` |
| 12 | 1 | `swift_retain` |
| 10 | 1 | `objc_autorelease` |
| 10 | 1 | `mach_msg2_trap` |
| 9 | 1 | `AG::Graph::UpdateStack::update()` |
| 9 | 1 | `_xzm_free_main` |
| 9 | 1 | `__kdebug_trace64` |
| 9 | 1 | `swift::RefCounts<swift::RefCountBitsT<(swift::RefCountInlinedness)1>>::incrementSlow(swift::RefCountBitsT<(swift::RefCountInlinedness)1>, unsigned int)` |
| 8 | 1 | `_xzm_xzone_malloc_tiny` |
| 7 | 1 | `_findAnySubviewNeedingAutoLayoutEngine` |
| 7 | 1 | `bool objc::DenseMapBase<objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::ObjcAssociation>, objc::DenseMapInfo<void cons` |

## back-home: 821 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 10 | 1 | `ViewsToolbarView.show(_:animated:)` |
| 10 | 1 | `closure #1 in closure #2 in implicit closure #1 in ViewsToolbarView.follow()` |
| 10 | 1 | `ViewsToolbarView.follow()` |
| 6 | 1 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 4 | 0 | `Vaults.start()` |
| 4 | 0 | `AppModel.openHome(inNewTab:)` |
| 4 | 0 | `specialized WindowModel.withMutation<A, B>(keyPath:_:)` |
| 4 | 0 | `closure #3 in VaultWindowRoot.body.getter` |
| 4 | 0 | `WindowModel.selectedBaseID.setter` |
| 4 | 0 | `closure #1 in WindowTitle.body.getter` |
| 4 | 0 | `WindowModel.applyWindowTitle()` |
| 4 | 0 | `WindowModel.setWindowTitle(_:subtitle:)` |
| 4 | 0 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 4 | 0 | `static PageTint.mix(_:into:amount:)` |
| 4 | 0 | `specialized static PageTint.mix(_:into:amount:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 75 | 9 | `objc_msgSend` |
| 20 | 2 | `<deduplicated_symbol>` |
| 16 | 2 | `swift_release` |
| 13 | 2 | `_xzm_free_main` |
| 12 | 1 | `AG::Graph::propagate_dirty(AG::AttributeID)` |
| 10 | 1 | `__kdebug_trace64` |
| 9 | 1 | `mach_msg2_trap` |
| 9 | 1 | `swift_retain` |
| 9 | 1 | `_platform_memmove` |
| 7 | 1 | `_xzm_xzone_malloc_tiny` |
| 7 | 1 | `NSViewGetTransformToAncestor` |
| 7 | 1 | `objc_retain` |
| 7 | 1 | `AG::LayoutDescriptor::Compare::operator()(unsigned char const*, unsigned char const*, unsigned char const*, unsigned long, unsigned long, unsigned int)` |
| 7 | 1 | `AGGraphSetOutputValue` |
| 7 | 1 | `bool swift::RefCounts<swift::RefCountBitsT<(swift::RefCountInlinedness)1>>::doDecrementSlow<(swift::PerformDeinit)1>(swift::RefCountBitsT<(swift::RefCountInline` |

## close-note: 781 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 9 | 1 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 6 | 1 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 6 | 1 | `static PageTint.mix(_:into:amount:)` |
| 6 | 1 | `specialized static PageTint.mix(_:into:amount:)` |
| 4 | 1 | `KeptHost.updateNSView(_:context:)` |
| 4 | 1 | `BoardColumn.drawCard(_:in:view:)` |
| 4 | 1 | `closure #1 in BoardRowView.init(frame:)` |
| 4 | 1 | `specialized CardFace.draw(_:)` |
| 4 | 1 | `@objc CardFace.draw(_:)` |
| 4 | 1 | `CardFace.draw(_:)` |
| 3 | 0 | `static NoteCard.draw(_:layout:in:view:model:coverImage:images:isSelected:)` |
| 3 | 0 | `specialized static NoteCard.draw(_:layout:in:view:model:coverImage:images:isSelected:)` |
| 3 | 0 | `NSAppearance.isDark.getter` |
| 2 | 0 | `static CellDrawing.paragraph(_:font:color:in:lineSpacing:)` |
| 2 | 0 | `Vaults.start()` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 136 | 17 | `objc_msgSend` |
| 45 | 6 | `NSBitSetFindNext` |
| 15 | 2 | `_platform_memmove` |
| 13 | 2 | `_engineVar_addForVariableIfNeeded` |
| 12 | 2 | `-[NSISEngine tryToAddConstraintWithMarker:expression:mutuallyExclusiveConstraints:]` |
| 11 | 1 | `AutoreleasePoolPage::add(objc_object*)` |
| 11 | 1 | `_xzm_xzone_malloc_tiny` |
| 10 | 1 | `objc_release` |
| 9 | 1 | `NSISLinExpAddVar` |
| 9 | 1 | `-[NSLayoutAnchor _nearestAncestorLayoutItem]` |
| 9 | 1 | `vars_index_with_insert` |
| 8 | 1 | `objc_autorelease` |
| 8 | 1 | `_xzm_free_main` |
| 8 | 1 | `-[NSLayoutConstraint _addLoweredExpression:toEngine:lastLoweredConstantWasRounded:mutuallyExclusiveConstraints:]` |
| 7 | 1 | `-[NSLayoutAnchor _anchorType]` |

## type: 780 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 277 | 36 | `closure #3 in VaultWindowRoot.body.getter` |
| 277 | 36 | `Vaults.start()` |
| 192 | 25 | `@objc MarkdownEditor.Coordinator.textDidChange(_:)` |
| 189 | 24 | `MarkdownEditor.Coordinator.textDidChange(_:)` |
| 135 | 17 | `static MarkdownStyler.style(_:lines:)` |
| 53 | 7 | `static MarkdownStyler.targets(for:in:)` |
| 53 | 7 | `specialized static MarkdownStyler.targets(for:in:)` |
| 52 | 7 | `MarkdownTextView.layoutTables(nearScreenOnly:)` |
| 49 | 6 | `String.makeContiguousUTF8()` |
| 49 | 6 | `static String._copying(_:)` |
| 48 | 6 | `specialized _copyCollectionToContiguousArray<A>(_:)` |
| 38 | 5 | `specialized Sequence._copySequenceContents(initializing:)` |
| 28 | 4 | `MarkdownFolds.refresh(_:caretLine:isShown:)` |
| 21 | 3 | `specialized Set.insert(_:)` |
| 21 | 3 | `specialized Set._Variant.insert(_:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 95 | 12 | `objc_msgSend` |
| 46 | 6 | `CFStringFindWithOptionsAndLocale` |
| 24 | 3 | `NSBitSetFindNext` |
| 20 | 3 | `icu::RegexMatcher::MatchAt(long long, signed char, UErrorCode&)` |
| 16 | 2 | `weak_entry_for_referent` |
| 16 | 2 | `icu::RegexMatcher::find(UErrorCode&)` |
| 15 | 2 | `-[NSAttributeDictionary objectForKey:]` |
| 14 | 2 | `<deduplicated_symbol>` |
| 10 | 1 | `-[NSLayoutAnchor _nearestAncestorLayoutItem]` |
| 10 | 1 | `_platform_memmove` |
| 10 | 1 | `AutoreleasePoolPage::add(objc_object*)` |
| 10 | 1 | `_xzm_free_main` |
| 9 | 1 | `-[NSBigMutableString getCharacters:range:]` |
| 9 | 1 | `objc_retain` |
| 8 | 1 | `-[NSBigMutableString characterAtIndex:]` |

## open-note: 714 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 13 | 2 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 11 | 2 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 11 | 2 | `static PageTint.mix(_:into:amount:)` |
| 11 | 2 | `specialized static PageTint.mix(_:into:amount:)` |
| 9 | 1 | `specialized TopPinnedLayout.sizeThatFits(proposal:subviews:cache:)` |
| 3 | 0 | `MarkdownEditor.updateNSView(_:context:)` |
| 2 | 0 | `WindowModel.selectedBaseID.setter` |
| 2 | 0 | `closure #3 in VaultWindowRoot.body.getter` |
| 2 | 0 | `WindowModel.reveal(_:)` |
| 2 | 0 | `AppModel.open(_:inNewTab:)` |
| 2 | 0 | `Vaults.start()` |
| 2 | 0 | `DateValue.body.getter` |
| 2 | 0 | `NSAppearance.isDark.getter` |
| 2 | 0 | `AccentChoice.color.getter` |
| 2 | 0 | `@nonobjc NSColor.__allocating_init(srgbRed:green:blue:alpha:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 97 | 14 | `objc_msgSend` |
| 55 | 8 | `NSBitSetFindNext` |
| 14 | 2 | `_engineVar_addForVariableIfNeeded` |
| 14 | 2 | `vars_index_with_insert` |
| 12 | 2 | `_platform_memmove` |
| 10 | 1 | `_NSGetBoolAppConfig` |
| 9 | 1 | `AutoreleasePoolPage::add(objc_object*)` |
| 9 | 1 | `objc_release` |
| 9 | 1 | `AG::Graph::propagate_dirty(AG::AttributeID)` |
| 8 | 1 | `<deduplicated_symbol>` |
| 8 | 1 | `_xzm_free_main` |
| 8 | 1 | `objc_autorelease` |
| 7 | 1 | `-[NSLayoutAnchor _nearestAncestorLayoutItem]` |
| 7 | 1 | `bool objc::DenseMapBase<objc::DenseMap<DisguisedPtr<objc_object>, objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::Objc` |
| 7 | 1 | `kdebug_trace` |

## home: 404 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 7 | 2 | `ViewsToolbarView.show(_:animated:)` |
| 7 | 2 | `closure #1 in closure #2 in implicit closure #1 in ViewsToolbarView.follow()` |
| 7 | 2 | `ViewsToolbarView.follow()` |
| 4 | 1 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 4 | 1 | `static PageTint.mix(_:into:amount:)` |
| 4 | 1 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 4 | 1 | `specialized static PageTint.mix(_:into:amount:)` |
| 4 | 1 | `ViewSegment.__allocating_init()` |
| 4 | 1 | `@objc ViewSegment.init()` |
| 4 | 1 | `ViewSegment.init()` |
| 3 | 1 | `specialized _VariadicView.Tree.init(_:content:)` |
| 2 | 0 | `Vaults.start()` |
| 2 | 0 | `NotesPages.isOnScreen.setter` |
| 2 | 0 | `AppModel.openHome(inNewTab:)` |
| 2 | 0 | `NotesPages.isOnScreen.didset` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 34 | 8 | `objc_msgSend` |
| 11 | 3 | `<deduplicated_symbol>` |
| 7 | 2 | `__kdebug_trace64` |
| 7 | 2 | `AG::Graph::propagate_dirty(AG::AttributeID)` |
| 7 | 2 | `_xzm_free_main` |
| 7 | 2 | `mach_msg2_trap` |
| 6 | 1 | `_xzm_xzone_malloc_tiny` |
| 6 | 1 | `swift_retain` |
| 5 | 1 | `AG::Graph::resolve_offset(AG::AttributeID, AGSwiftMetadata const*, unsigned int) const` |
| 5 | 1 | `bool objc::DenseMapBase<objc::SmallDenseMap<void const*, objc::ObjcAssociation, 1u, objc::DenseMapValueInfo<objc::ObjcAssociation>, objc::DenseMapInfo<void cons` |
| 4 | 1 | `objc_retain` |
| 4 | 1 | `_platform_memmove` |
| 4 | 1 | `objc_opt_class` |
| 3 | 1 | `swift_release` |
| 3 | 1 | `bool swift::RefCounts<swift::RefCountBitsT<(swift::RefCountInlinedness)1>>::doDecrementSlow<(swift::PerformDeinit)1>(swift::RefCountBitsT<(swift::RefCountInline` |

## long-note: 403 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 106 | 26 | `MarkdownEditor.updateNSView(_:context:)` |
| 106 | 26 | `static MarkdownStyler.style(_:lines:)` |
| 88 | 22 | `static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 53 | 13 | `thunk for @escaping @callee_guaranteed (@guaranteed NSTextCheckingResult?, @unowned NSMatchingFlags, @unowned UnsafeMutablePointer<ObjCBool>) -> ()` |
| 22 | 5 | `partial apply for closure #11 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 22 | 5 | `closure #11 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 20 | 5 | `partial apply for closure #6 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 19 | 5 | `MarkdownTextView.layoutTables(nearScreenOnly:)` |
| 14 | 3 | `syntax #1 (_:) in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 14 | 3 | `thunk for @escaping @callee_guaranteed (@in_guaranteed Any?, @unowned _NSRange, @unowned UnsafeMutablePointer<ObjCBool>) -> ()` |
| 13 | 3 | `specialized syntax #1 (_:) in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 13 | 3 | `addFont #1 (_:bold:italic:size:) in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |
| 13 | 3 | `specialized static MarkdownStyler.styleTable(_:in:layouts:)` |
| 13 | 3 | `static MarkdownStyler.styleTable(_:in:layouts:)` |
| 12 | 3 | `closure #7 in static MarkdownStyler.apply(to:in:activeLine:images:tables:diagrams:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 40 | 10 | `objc_msgSend` |
| 20 | 5 | `NSBitSetFindNext` |
| 10 | 2 | `-[NSISEngine tryToAddConstraintWithMarker:expression:mutuallyExclusiveConstraints:]` |
| 9 | 2 | `_platform_memmove` |
| 8 | 2 | `objc_release` |
| 7 | 2 | `<deduplicated_symbol>` |
| 5 | 1 | `icu::RegexMatcher::MatchAt(long long, signed char, UErrorCode&)` |
| 5 | 1 | `__CF_IS_OBJC` |
| 5 | 1 | `CFStringFindWithOptionsAndLocale` |
| 5 | 1 | `_xzm_free_main` |
| 5 | 1 | `_NSGetBoolAppConfig` |
| 5 | 1 | `vars_index_with_insert` |
| 4 | 1 | `NSISLinExpScaleByWithDroppedColProcessor` |
| 4 | 1 | `_xzm_xzone_malloc_tiny` |
| 4 | 1 | `icu::RegexMatcher::find(UErrorCode&)` |

## back-base: 176 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 12 | 7 | `closure #1 in variable initialization expression of static Palette.resolvedPage` |
| 9 | 5 | `static PageTint.page(over:dark:isBoring:accent:)` |
| 9 | 5 | `static PageTint.mix(_:into:amount:)` |
| 9 | 5 | `specialized static PageTint.mix(_:into:amount:)` |
| 3 | 2 | `AppModel.openBase(_:inNewTab:)` |
| 3 | 2 | `closure #3 in VaultWindowRoot.body.getter` |
| 3 | 2 | `Vaults.start()` |
| 3 | 2 | `WindowModel.selectedBaseID.setter` |
| 3 | 2 | `NotesHost.updateNSView(_:context:)` |
| 3 | 2 | `closure #1 in WindowTitle.body.getter` |
| 3 | 2 | `WindowModel.applyWindowTitle()` |
| 3 | 2 | `WindowModel.setWindowTitle(_:subtitle:)` |
| 3 | 2 | `NSAppearance.isDark.getter` |
| 3 | 2 | `BaseRow.body.getter` |
| 2 | 1 | `specialized _VariadicView.Tree.init(_:content:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 13 | 7 | `objc_msgSend` |
| 8 | 5 | `mach_msg2_trap` |
| 6 | 3 | `<deduplicated_symbol>` |
| 4 | 2 | `__kdebug_trace64` |
| 3 | 2 | `_xzm_free_main` |
| 3 | 2 | `-[__NSCFString isEqual:]` |
| 3 | 2 | `__CF_IS_OBJC` |
| 3 | 2 | `CA::Layer::collect_animations_(double, double*, CA::Layer::CollectAnimationsData*)` |
| 2 | 1 | `swift_bridgeObjectRelease` |
| 2 | 1 | `AG::Graph::UpdateStack::update()` |
| 2 | 1 | `_platform_memmove` |
| 2 | 1 | `NSViewGetTransformToAncestor` |
| 2 | 1 | `destroy for ClosedRange<>.Index` |
| 2 | 1 | `getCache(swift::TargetTypeContextDescriptor<swift::InProcess> const&)` |
| 2 | 1 | `_NSGetBoolAppConfig` |

## next-note: 156 ms on the main thread

Agate's own functions, time spent in them and what they called:

| ms | % | Function |
|---|---|---|
| 8 | 5 | `specialized TopPinnedLayout.sizeThatFits(proposal:subviews:cache:)` |
| 3 | 2 | `MarkdownEditor.updateNSView(_:context:)` |
| 2 | 1 | `specialized static Counts.notes(_:)` |
| 2 | 1 | `WindowModel.subtitle.getter` |
| 2 | 1 | `static Counts.notes(_:)` |
| 2 | 1 | `WindowTitle.body.getter` |
| 2 | 1 | `FieldEyeButton.body.getter` |
| 2 | 1 | `FieldVisibility.actionTitle.getter` |
| 2 | 1 | `WindowModel.selectedBaseID.setter` |
| 2 | 1 | `closure #3 in VaultWindowRoot.body.getter` |
| 2 | 1 | `WindowModel.reveal(_:)` |
| 2 | 1 | `AppModel.open(_:inNewTab:)` |
| 2 | 1 | `Vaults.start()` |
| 2 | 1 | `BoardColumn.drawCard(_:in:view:)` |
| 2 | 1 | `closure #1 in BoardRowView.init(frame:)` |

Where the time is spent itself (any library):

| ms | % | Function |
|---|---|---|
| 20 | 13 | `objc_msgSend` |
| 7 | 4 | `<deduplicated_symbol>` |
| 3 | 2 | `NSBitSetAddIndex` |
| 3 | 2 | `objc_autorelease` |
| 3 | 2 | `__56-[NSISEngine chooseHeadForRow:chosenCol:outNewToEngine:]_block_invoke` |
| 3 | 2 | `_xzm_free_main` |
| 3 | 2 | `swift_release` |
| 2 | 1 | `vars_index_with_insert` |
| 2 | 1 | `_engineVar_addForVariableIfNeeded` |
| 2 | 1 | `NSBitSetFindNext` |
| 2 | 1 | `objc_retain` |
| 2 | 1 | `-[NSISRestrictedToNonNegativeVariable valueRestriction]` |
| 2 | 1 | `objc_release` |
| 2 | 1 | `-[NSView(NSConstraintBasedLayoutInternal) nsis_orientationHintForVariable:]` |
| 2 | 1 | `swift::MetadataCacheKey::operator==(swift::MetadataCacheKey const&) const` |

