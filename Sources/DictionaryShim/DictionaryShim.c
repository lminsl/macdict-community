// Thin C shim over the private DictionaryServices record API.
#include "DictionaryShim.h"

#include <CoreServices/CoreServices.h>

typedef const struct __DCSRecord *DCSRecordRef;

extern CFArrayRef DCSCopyAvailableDictionaries(void);
extern CFArrayRef DCSGetActiveDictionaries(void);
extern DCSDictionaryRef DCSDictionaryCreateWithIdentifier(CFStringRef identifier);
extern CFStringRef DCSDictionaryGetIdentifier(DCSDictionaryRef dictionary);
extern CFStringRef DCSDictionaryGetName(DCSDictionaryRef dictionary);
extern CFStringRef DCSDictionaryGetShortName(DCSDictionaryRef dictionary);
extern CFStringRef DCSDictionaryGetPrimaryLanguage(DCSDictionaryRef dictionary);
extern CFURLRef DCSDictionaryGetURL(DCSDictionaryRef dictionary);
extern CFArrayRef DCSCopyRecordsForSearchString(DCSDictionaryRef dictionary, CFStringRef string, unsigned long method, long maxRecords);
extern CFStringRef DCSRecordGetHeadword(DCSRecordRef record);
extern CFStringRef DCSRecordGetRawHeadword(DCSRecordRef record);
extern CFStringRef DCSRecordGetTitle(DCSRecordRef record);
extern CFStringRef DCSRecordGetAnchor(DCSRecordRef record);
extern CFStringRef DCSRecordGetString(DCSRecordRef record);
extern CFStringRef DCSRecordCopyData(DCSRecordRef record, long outputStyle);

static const CFStringRef kIdentifierKey = CFSTR("identifier");
static const CFStringRef kNameKey = CFSTR("name");
static const CFStringRef kShortNameKey = CFSTR("shortName");
static const CFStringRef kLanguageKey = CFSTR("language");
static const CFStringRef kPathKey = CFSTR("path");
static const CFStringRef kHeadwordKey = CFSTR("headword");
static const CFStringRef kRawHeadwordKey = CFSTR("rawHeadword");
static const CFStringRef kTitleKey = CFSTR("title");
static const CFStringRef kAnchorKey = CFSTR("anchor");
static const CFStringRef kRecordStringKey = CFSTR("recordString");
static const CFStringRef kHTMLKey = CFSTR("html");
static const CFStringRef kRawHTMLKey = CFSTR("rawHTML");
static const CFStringRef kPlainTextKey = CFSTR("plainText");

static void set_if_present(CFMutableDictionaryRef dictionary, CFStringRef key, CFTypeRef value) {
    if (value) {
        CFDictionarySetValue(dictionary, key, value);
    }
}

static void append_dictionary_info(CFMutableArrayRef output, DCSDictionaryRef dictionary) {
    CFMutableDictionaryRef item = CFDictionaryCreateMutable(
        kCFAllocatorDefault,
        0,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    );
    if (!item) {
        return;
    }

    set_if_present(item, kIdentifierKey, DCSDictionaryGetIdentifier(dictionary));
    set_if_present(item, kNameKey, DCSDictionaryGetName(dictionary));
    set_if_present(item, kShortNameKey, DCSDictionaryGetShortName(dictionary));
    set_if_present(item, kLanguageKey, DCSDictionaryGetPrimaryLanguage(dictionary));

    CFURLRef url = DCSDictionaryGetURL(dictionary);
    if (url) {
        CFStringRef path = CFURLCopyFileSystemPath(url, kCFURLPOSIXPathStyle);
        set_if_present(item, kPathKey, path);
        if (path) {
            CFRelease(path);
        }
    }

    CFArrayAppendValue(output, item);
    CFRelease(item);
}

static void append_dictionary_collection(CFMutableArrayRef output, CFTypeRef dictionaries) {
    if (!dictionaries) {
        return;
    }

    if (CFGetTypeID(dictionaries) == CFArrayGetTypeID()) {
        CFArrayRef array = (CFArrayRef)dictionaries;
        CFIndex count = CFArrayGetCount(array);
        for (CFIndex index = 0; index < count; index++) {
            append_dictionary_info(output, (DCSDictionaryRef)CFArrayGetValueAtIndex(array, index));
        }
        return;
    }

    if (CFGetTypeID(dictionaries) == CFSetGetTypeID()) {
        CFSetRef set = (CFSetRef)dictionaries;
        CFIndex count = CFSetGetCount(set);
        const void **values = calloc((size_t)count, sizeof(void *));
        if (!values) {
            return;
        }
        CFSetGetValues(set, values);
        for (CFIndex index = 0; index < count; index++) {
            append_dictionary_info(output, (DCSDictionaryRef)values[index]);
        }
        free(values);
    }
}

CFArrayRef _Nullable MDCopyDictionaries(Boolean activeOnly) {
    CFMutableArrayRef output = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    if (!output) {
        return NULL;
    }

    CFTypeRef dictionaries = activeOnly ? DCSGetActiveDictionaries() : DCSCopyAvailableDictionaries();
    append_dictionary_collection(output, dictionaries);
    if (!activeOnly && dictionaries) {
        CFRelease(dictionaries);
    }

    return output;
}

CFArrayRef _Nullable MDCopyRecords(CFStringRef identifier, CFStringRef term, unsigned long method, long maxRecords, unsigned int flags) {
    DCSDictionaryRef dictionary = DCSDictionaryCreateWithIdentifier(identifier);
    if (!dictionary) {
        return NULL;
    }

    CFArrayRef records = DCSCopyRecordsForSearchString(dictionary, term, method, maxRecords);
    CFMutableArrayRef output = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    if (!output) {
        if (records) {
            CFRelease(records);
        }
        CFRelease(dictionary);
        return NULL;
    }

    if (records) {
        CFIndex count = CFArrayGetCount(records);
        for (CFIndex index = 0; index < count; index++) {
            DCSRecordRef record = (DCSRecordRef)CFArrayGetValueAtIndex(records, index);
            CFMutableDictionaryRef item = CFDictionaryCreateMutable(
                kCFAllocatorDefault, 0,
                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            if (!item) {
                continue;
            }
            set_if_present(item, kHeadwordKey, DCSRecordGetHeadword(record));
            set_if_present(item, kRawHeadwordKey, DCSRecordGetRawHeadword(record));
            set_if_present(item, kTitleKey, DCSRecordGetTitle(record));
            set_if_present(item, kAnchorKey, DCSRecordGetAnchor(record));
            set_if_present(item, kRecordStringKey, DCSRecordGetString(record));

            if (flags & MDRecordIncludeHTML) {
                CFStringRef html = DCSRecordCopyData(record, 1);
                set_if_present(item, kHTMLKey, html);
                if (html) { CFRelease(html); }
            }
            if (flags & MDRecordIncludePlainText) {
                CFStringRef text = DCSRecordCopyData(record, 3);
                set_if_present(item, kPlainTextKey, text);
                if (text) { CFRelease(text); }
            }
            if (flags & MDRecordIncludeRawHTML) {
                CFStringRef raw = DCSRecordCopyData(record, 0);
                set_if_present(item, kRawHTMLKey, raw);
                if (raw) { CFRelease(raw); }
            }
            CFArrayAppendValue(output, item);
            CFRelease(item);
        }
        CFRelease(records);
    }

    CFRelease(dictionary);
    return output;
}
