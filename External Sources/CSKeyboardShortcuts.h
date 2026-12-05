#import <Cocoa/Cocoa.h>

#import "KFTypeSelectTableView.h"

#define CSCmd NSEventModifierFlagCommand
#define CSAlt NSEventModifierFlagOption
#define CSCtrl NSEventModifierFlagControl
#define CSShift NSEventModifierFlagShift

@class CSKeyStroke, CSAction;

NS_ASSUME_NONNULL_BEGIN

@interface CSKeyboardShortcuts : NSObject {
	NSArray<CSAction *> *actions;
}

+ (NSArray<CSAction *> *)parseMenu:(NSMenu *)menu;
+ (NSArray<CSAction *> *)parseMenu:(NSMenu *)menu
						 namespace:(NSMutableSet<NSString *> *)aNamespace;
// As above; each action's section is the title of the menu bar menu it is in.
+ (NSArray<CSAction *> *)parseMenu:(NSMenu *)menu
						 namespace:(NSMutableSet<NSString *> *)aNamespace
						   section:(nullable NSString *)section;

@property (class, readonly, retain, nullable)
	CSKeyboardShortcuts *defaultShortcuts;

- (instancetype)init;

// In the order they were added: the menus' actions in menu order, then the others.
@property (readonly, copy) NSArray<CSAction *> *actions;

- (void)addActions:(NSArray<CSAction *> *)actions;
- (void)addActionsFromMenu:(NSMenu *)mainmenu;
- (void)addShortcuts:
	(NSDictionary<NSString *, NSArray<CSAction *> *> *)shortcuts;

- (void)resetToDefaults;

- (BOOL)handleKeyEvent:(NSEvent *)event;
- (nullable CSAction *)actionForEvent:(NSEvent *)event;
- (nullable CSAction *)actionForEvent:(NSEvent *)event
					ignoringModifiers:(NSEventModifierFlags)ignoredmods;
- (nullable CSKeyStroke *)findKeyStrokeForEvent:(NSEvent *)event
										  index:(NSInteger *)index;

@end

@interface CSAction : NSObject {
	NSString *title, *identifier;
	SEL sel;
	id target;
	NSMenuItem *item;
	NSImage *fullimage;
	int spacing;

	NSMutableArray *shortcuts, *defshortcuts;
	NSString *section;
}

+ (CSAction *)actionWithTitle:(NSString *)acttitle selector:(SEL)selector;
+ (CSAction *)actionWithTitle:(NSString *)acttitle
				   identifier:(nullable NSString *)ident
					 selector:(SEL)selector;
+ (CSAction *)actionWithTitle:(NSString *)acttitle
				   identifier:(nullable NSString *)ident
					 selector:(SEL)selector
			  defaultShortcut:(CSKeyStroke *)defshortcut;
+ (CSAction *)actionWithTitle:(NSString *)acttitle identifier:(NSString *)ident;
+ (CSAction *)actionFromMenuItem:(NSMenuItem *)item
					   namespace:(NSMutableSet<NSString *> *)aNamespace
	NS_SWIFT_UNAVAILABLE("use CSAction(menuItem:namespace:) instead");

- (instancetype)initWithTitle:(NSString *)acttitle
				   identifier:(nullable NSString *)ident
					 selector:(nullable SEL)selector
					   target:(nullable id)acttarget
			  defaultShortcut:(nullable CSKeyStroke *)defshortcut;
- (instancetype)initWithMenuItem:(NSMenuItem *)menuitem
					   namespace:(NSMutableSet<NSString *> *)aNamespace;

@property (readonly, copy) NSString *title;
@property (readonly, copy) NSString *identifier;
@property (readonly, nullable) SEL selector;
@property (readonly, getter=isMenuItem) BOOL menuItem;
// The heading the action is listed under in the shortcuts list, such as the menu it
// is in.
@property (copy, nullable) NSString *section;

- (void)setDefaultShortcuts:(NSArray<CSKeyStroke *> *)shortcutarray;
- (void)addDefaultShortcut:(CSKeyStroke *)shortcut;
- (void)addDefaultShortcuts:(NSArray<CSKeyStroke *> *)shortcutarray;

@property (copy, null_resettable) NSArray<CSKeyStroke *> *shortcuts;

- (void)resetToDefaults;
- (void)loadCustomizations;
- (void)updateMenuItem;

- (BOOL)perform:(NSEvent *)event;

@property (readonly, retain, nullable) NSImage *shortcutsImage;
- (void)clearImage;

- (NSSize)imageSizeWithDropSize:(NSSize)dropsize;
- (void)drawAtPoint:(NSPoint)point
		   selected:(nullable CSKeyStroke *)selected
		 dropBefore:(nullable CSKeyStroke *)dropbefore
		   dropSize:(NSSize)dropsize;

- (nullable CSKeyStroke *)findKeyAtPoint:(NSPoint)point offset:(NSPoint)offset;
- (NSPoint)findLocationOfKey:(CSKeyStroke *)searchkey offset:(NSPoint)offset;
- (nullable CSKeyStroke *)findKeyAfterDropPoint:(NSPoint)point
										 offset:(NSPoint)offset;

- (NSComparisonResult)compare:(CSAction *)other;

@end

@interface CSKeyStroke : NSObject {
	NSString *chr;
	NSEventModifierFlags mod;
	NSImage *img;
}

+ (CSKeyStroke *)keyForCharacter:(NSString *)character
					   modifiers:(NSEventModifierFlags)modifiers;
+ (CSKeyStroke *)keyForCharCode:(unichar)character
					  modifiers:(NSEventModifierFlags)modifiers;
+ (nullable CSKeyStroke *)keyFromMenuItem:(NSMenuItem *)item;
+ (CSKeyStroke *)keyFromEvent:(NSEvent *)event;
+ (CSKeyStroke *)keyFromDictionary:(NSDictionary *)dict;

+ (NSArray<CSKeyStroke *> *)keysFromDictionaries:
	(NSArray<NSDictionary<NSString *, id> *> *)dicts;
+ (NSArray<NSDictionary<NSString *, id> *> *)dictionariesFromKeys:
	(NSArray<CSKeyStroke *> *)keys;

- (instancetype)initWithCharacter:(NSString *)character
						modifiers:(NSEventModifierFlags)modifiers;

@property (readonly, copy) NSString *character;
@property (readonly) NSEventModifierFlags modifiers;
@property (readonly) NSDictionary<NSString *, id> *dictionary;

@property (readonly, retain) NSImage *image;

- (BOOL)matchesEvent:(NSEvent *)event
	ignoringModifiers:(NSEventModifierFlags)ignoredmods;

@property (readonly, copy) NSString *description;
@property (readonly, copy) NSString *descriptionOfModifiers;
@property (readonly, copy) NSString *descriptionOfCharacter;

@end

// Whether the Keyboard settings show an action for a search text: its title or a
// shortcut contains the text, or the text names one of its shortcuts ("cmd+a", "⌘A",
// "ctrl shift 1", "opt" for every shortcut with Option, ...).
BOOL CSActionMatchesSearchText(CSAction *action, NSString *text);

@interface CSKeyboardList
	: KFTypeSelectTableView <NSTableViewDataSource, NSTableViewDelegate,
							 NSDraggingSource, NSDraggingDestination> {
	__unsafe_unretained CSKeyStroke *selected;
	__unsafe_unretained CSAction *dropaction;
	__unsafe_unretained CSKeyStroke *dropbefore;
	NSSize dropsize;

	CSKeyboardShortcuts *keyboardShortcuts;
	IBOutlet NSTextField *infoTextField;
	IBOutlet NSControl *addButton;
	IBOutlet NSControl *removeButton;
	IBOutlet NSControl *resetButton;
	IBOutlet NSSearchField *searchField;

	NSString *filterText;	   // what the search field above the list holds
	NSArray *filteredActions; // the actions shown in the list, or nil for all
	NSArray *rows;			   // the list's rows: section titles (strings) and actions
}

- (void)awakeFromNib;

- (void)mouseDown:(NSEvent *)event;

- (nullable CSAction *)getActionForLocation:(NSPoint)point
								   hasFrame:(nullable NSRect *)frame;

- (void)updateButtons;

@property (strong, nonatomic) IBOutlet CSKeyboardShortcuts *keyboardShortcuts;

- (CSAction *)getSelectedAction;

- (IBAction)addShortcut:(nullable id)sender;
- (IBAction)removeShortcut:(nullable id)sender;
- (IBAction)resetToDefaults:(nullable id)sender;
- (IBAction)resetAll:(nullable id)sender;

// The actions shown in the list: all of them, or those matching the filter.
@property (readonly, copy) NSArray<CSAction *> *visibleActions;
// The action in a row, or nil for a section heading.
- (nullable CSAction *)actionAtRow:(NSInteger)row;

// Action of the search field: shows only the actions whose name or one of
// whose shortcuts contains the text.
- (IBAction)filterChanged:(nullable id)sender;

@end

@interface NSEvent (CSKeyboardShortcutsAdditions)

+ (NSString *)remapCharacters:(NSString *)characters;

- (NSString *)charactersIgnoringAllModifiers;
- (NSString *)remappedCharacters;
- (NSString *)remappedCharactersIgnoringAllModifiers;

@end

NS_ASSUME_NONNULL_END
