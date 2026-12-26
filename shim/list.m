// Why this is Objective-C: NSTableView takes its rows from a data source and delegate, which Blood
// 0.0.22 cannot implement here (see rules.m), and macOS words dates through formatters that keep state.
// Blood gives this list plain rows; it reports clicks.
#import "events.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const CGFloat icon_size = 16;
static const CGFloat header_height = 30;

@interface VeinRow : NSTableRowView
@end
@implementation VeinRow
// The keyboard is in the search field, whose arrow keys move the selection here, so it is the active one.
- (BOOL)isEmphasized { return self.isSelected; }
@end

@interface VeinTable : NSTableView
@end
@implementation VeinTable
// Clicking a row must not take the keyboard from the page or a text field.
- (BOOL)acceptsFirstResponder { return NO; }
@end

@interface VeinList : NSScrollView <NSTableViewDataSource, NSTableViewDelegate>
@property (copy) NSString *source;
// Each is a header, with one cell, or a row with four: icon, title, detail and time.
@property (copy) NSArray<NSArray<NSString *> *> *rows;
@property (strong) VeinTable *table;
@property (strong) NSStackView *empty;
@end

// Icons by site, as Blood handed them over.
static NSMutableDictionary<NSString *, NSImage *> *site_icons;

void vein_keep_icon(const char *site, const char *colors)
{
    if (!site_icons) {
        site_icons = [NSMutableDictionary new];
    }
    site_icons[@(site)] = (__bridge_transfer NSImage *)vein_new_icon(colors);
}

void vein_forget_icons(void) { [site_icons removeAllObjects]; }

// `name` is a site, the path of a file, "@" and the name of a symbol, or empty.
static NSImage *image_named(NSString *name)
{
    if ([name hasPrefix:@"@"]) {
        return [NSImage imageWithSystemSymbolName:[name substringFromIndex:1] accessibilityDescription:@""];
    }
    if ([name hasPrefix:@"/"]) {
        return [NSFileManager.defaultManager fileExistsAtPath:name] ? [NSWorkspace.sharedWorkspace iconForFile:name]
            : [NSWorkspace.sharedWorkspace iconForContentType:[UTType typeWithFilenameExtension:name.pathExtension] ?: UTTypeData];
    }
    NSImage *icon = site_icons[name];
    if (!icon) {
        return [NSImage imageWithSystemSymbolName:@"globe" accessibilityDescription:@""];
    }
    // Many icons are black, so in dark mode they get something light to stand on.
    return [NSImage imageWithSize:NSMakeSize(icon_size, icon_size) flipped:NO drawingHandler:^(NSRect all) {
        [vein_theme(VeinIconPlate) setFill];
        [[NSBezierPath bezierPathWithRoundedRect:all xRadius:3 yRadius:3] fill];
        [icon drawInRect:NSInsetRect(all, 1, 1)];
        return YES;
    }];
}

static NSTextField *label(NSString *text, NSFont *font, NSColor *color)
{
    NSTextField *field = [NSTextField labelWithString:text];
    field.font = font;
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return field;
}

@implementation VeinList

- (instancetype)initWithRowHeight:(CGFloat)height
{
    self = [super initWithFrame:NSZeroRect];
    self.rows = @[];
    self.table = [VeinTable new];
    self.table.rowHeight = height;
    self.table.headerView = nil;
    self.table.style = NSTableViewStyleInset;
    self.table.floatsGroupRows = NO;
    self.table.backgroundColor = NSColor.clearColor;
    self.table.intercellSpacing = NSMakeSize(0, 0);
    self.table.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    [self.table addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"row"]];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.target = self;
    self.table.action = @selector(clicked:);
    self.documentView = self.table;
    self.drawsBackground = NO;
    self.hasVerticalScroller = YES;
    self.autohidesScrollers = YES;
    return self;
}

- (BOOL)is_header:(NSInteger)row { return self.rows[row].count == 1; }

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return self.rows.count; }

- (NSTableRowView *)tableView:(NSTableView *)table rowViewForRow:(NSInteger)row { return [VeinRow new]; }

- (BOOL)tableView:(NSTableView *)table shouldSelectRow:(NSInteger)row { return ![self is_header:row]; }

- (CGFloat)tableView:(NSTableView *)table heightOfRow:(NSInteger)row
{
    return ![self is_header:row] ? table.rowHeight : row ? header_height : header_height - 8;
}

- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSArray<NSString *> *cells = self.rows[row];
    NSTableCellView *cell = [NSTableCellView new];
    NSColor *quiet = NSColor.secondaryLabelColor;
    if ([self is_header:row]) {
        NSTextField *day = label(cells[0], [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold], quiet);
        day.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:day];
        [day.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor].active = YES;
        [day.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor].active = YES;
        [day.bottomAnchor constraintEqualToAnchor:cell.bottomAnchor constant:-4].active = YES;
        return cell;
    }

    NSImageView *icon = [NSImageView imageViewWithImage:image_named(cells[0])];
    icon.contentTintColor = quiet;
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    NSTextField *title = label(cells[1], [NSFont systemFontOfSize:NSFont.systemFontSize], NSColor.labelColor);
    NSTextField *detail = label(cells[2], [NSFont systemFontOfSize:NSFont.smallSystemFontSize], quiet);
    NSTextField *time = label(cells[3], [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightRegular], quiet);
    detail.alignment = time.alignment = NSTextAlignmentRight;
    cell.textField = title;
    cell.imageView = icon;

    NSView *before = nil;
    for (NSView *view in cells[3].length ? @[ icon, title, detail, time ] : @[ icon, title, detail ]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        // Directly in the cell, which tells them when the row is selected.
        [cell addSubview:view];
        [view.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor].active = YES;
        [view.leadingAnchor constraintEqualToAnchor:before ? before.trailingAnchor : cell.leadingAnchor constant:before ? 8 : 0].active = YES;
        before = view;
    }
    [before.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor].active = YES;
    [icon.widthAnchor constraintEqualToConstant:icon_size].active = YES;
    [icon.heightAnchor constraintEqualToConstant:icon_size].active = YES;
    [detail.widthAnchor constraintLessThanOrEqualToAnchor:cell.widthAnchor multiplier:0.4].active = YES;
    if (cells[3].length) {
        // Wide enough for any time, so the details end in one line.
        [time.widthAnchor constraintGreaterThanOrEqualToConstant:58].active = YES;
        [time setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    // The title takes the room that is left, and gives way first.
    [title setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [title setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [detail setContentCompressionResistancePriority:300 forOrientation:NSLayoutConstraintOrientationHorizontal];
    cell.toolTip = cells[1];
    return cell;
}

// Blood counts rows without the headers.
- (NSInteger)place_of:(int64_t)number
{
    for (NSUInteger row = 0; row < self.rows.count; row++) {
        if (![self is_header:row] && number-- == 0) {
            return row;
        }
    }
    return -1;
}

- (void)clicked:(id)sender { [self pick:self.table.clickedRow]; }

- (void)pick:(NSInteger)clicked
{
    if (clicked < 0 || clicked >= (NSInteger)self.rows.count || [self is_header:clicked]) {
        return;
    }
    int64_t number = 0;
    for (NSInteger row = 0; row < clicked; row++) {
        number += ![self is_header:row];
    }
    vein_push(VeinRowClicked, (__bridge void *)self, number, 0, nil, nil);
}

@end

void *vein_new_list(double row_height)
{
    return (__bridge_retained void *)[[VeinList alloc] initWithRowHeight:row_height];
}

// One row or header per line, its cells separated by tabs. Unchanged rows are left alone.
void vein_set_rows(void *handle, const char *text, int64_t selected)
{
    VeinList *list = (__bridge VeinList *)handle;
    NSString *source = @(text);
    if (![source isEqualToString:list.source]) {
        NSMutableArray *rows = [NSMutableArray new];
        for (NSString *line in [source componentsSeparatedByString:@"\n"]) {
            NSArray *cells = [line componentsSeparatedByString:@"\t"];
            if (cells.count == 4 || (cells.count == 1 && line.length)) {
                [rows addObject:cells];
            }
        }
        list.source = source;
        list.rows = rows;
        [list.table reloadData];
    }
    NSInteger row = selected < 0 ? -1 : [list place_of:selected];
    if (row >= 0) {
        [list.table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
        // With its header, if it has one.
        [list.table scrollRowToVisible:row && [list is_header:row - 1] ? row - 1 : row];
        [list.table scrollRowToVisible:row];
    } else {
        [list.table deselectAll:nil];
    }
}

// For hidden test runs: a click on a line of the list, headers counted.
void vein_pick_line(void *handle, int64_t line) { [(__bridge VeinList *)handle pick:line]; }

// What the list says while it has no rows; nothing if `title` is empty.
void vein_set_empty(void *handle, const char *symbol, const char *title, const char *detail)
{
    VeinList *list = (__bridge VeinList *)handle;
    [list.empty removeFromSuperview];
    list.empty = nil;
    if (!title[0]) {
        return;
    }
    NSImageView *image = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@(symbol) accessibilityDescription:@""]];
    image.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:36 weight:NSFontWeightLight];
    image.contentTintColor = NSColor.tertiaryLabelColor;
    list.empty = [NSStackView stackViewWithViews:@[ image,
        label(@(title), [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold], NSColor.secondaryLabelColor),
        label(@(detail), [NSFont systemFontOfSize:NSFont.systemFontSize], NSColor.secondaryLabelColor) ]];
    list.empty.orientation = NSUserInterfaceLayoutOrientationVertical;
    list.empty.spacing = 8;
    // By hand: a scroll view arranges only its own parts.
    NSSize size = list.empty.fittingSize, room = list.bounds.size;
    list.empty.frame = NSMakeRect(round((room.width - size.width) / 2), round((room.height - size.height) / 2), size.width, size.height);
    list.empty.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin;
    [list addSubview:list.empty];
}

// MARK: Dates, as macOS writes them where the user lives

static const char *worded(NSDateFormatter *formatter, int64_t seconds)
{
    static NSString *kept;
    kept = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:seconds]];
    return kept.UTF8String;
}

// "Today", "Yesterday" or the date in full.
const char *vein_day_text(int64_t seconds)
{
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.dateStyle = NSDateFormatterFullStyle;
        formatter.doesRelativeDateFormatting = YES;
    }
    return worded(formatter, seconds);
}

const char *vein_time_text(int64_t seconds)
{
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.timeStyle = NSDateFormatterShortStyle;
    }
    return worded(formatter, seconds);
}

// The date in short, for a list that is not in order of time.
const char *vein_date_text(int64_t seconds)
{
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.dateStyle = NSDateFormatterMediumStyle;
        formatter.doesRelativeDateFormatting = YES;
    }
    return worded(formatter, seconds);
}
