#ifndef DICTIONARY_SHIM_H
#define DICTIONARY_SHIM_H

#include <CoreFoundation/CoreFoundation.h>

CF_ASSUME_NONNULL_BEGIN

/// Bit flags for MDCopyRecords: which record bodies to copy.
enum {
    MDRecordIncludeHTML = 1 << 0,      // DCSRecordCopyData style 1 (application HTML)
    MDRecordIncludePlainText = 1 << 1, // DCSRecordCopyData style 3 (plain text)
    MDRecordIncludeRawHTML = 1 << 2    // DCSRecordCopyData style 0 (raw XHTML)
};

/// Array of dictionaries {identifier, name, shortName, language, path}.
CFArrayRef _Nullable MDCopyDictionaries(Boolean activeOnly) CF_RETURNS_RETAINED;

/// Array of records {headword, rawHeadword, title, anchor, recordString, html?, plainText?, rawHTML?}.
/// method: 0 = exact, 1 = prefix, 2 = common prefix (DCSCopyRecordsForSearchString).
/// Returns NULL when the dictionary identifier is unknown.
CFArrayRef _Nullable MDCopyRecords(CFStringRef identifier, CFStringRef term, unsigned long method, long maxRecords, unsigned int flags) CF_RETURNS_RETAINED;

CF_ASSUME_NONNULL_END

#endif
