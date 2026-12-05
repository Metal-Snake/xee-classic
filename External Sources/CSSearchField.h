#import <Cocoa/Cocoa.h>

// A search field in which Command-A selects its text. The app has no Select All menu
// item, and Command-A is the shortcut of Automatic Orientation in the viewer; so only
// while someone types in this field does Command-A select all, everywhere else it keeps
// its meaning.
@interface CSSearchField : NSSearchField
@end
