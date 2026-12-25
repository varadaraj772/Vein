// Why this is Objective-C: NSTableView takes its rows from a data source and delegate, which Blood
// 0.0.22 cannot implement here (see rules.m). Blood gives this list plain rows; it reports clicks.
#import "events.h"

static NSPasteboardType const row_type = @"io.github.varadaraj772.vein.row";

@interface VeinRow : NSTableRowView
@end
@implementation VeinRow
- (void)drawSelectionInRect:(NSRect)rect
{
    [[NSColor colorWithSRGBRed:220 / 255.0 green:31 / 255.0 blue:58 / 255.0 alpha:0.28] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 6, 1) xRadius:7 yRadius:7] fill];
}
- (BOOL)isEmphasized { return NO; }
@end

@interface VeinTable : NSTableView
@end
@implementation VeinTable
// Clicking a row must not take the keyboard from the page or a text field.
- (BOOL)acceptsFirstResponder { return NO; }
@end

@interface VeinList : NSScrollView <NSTableViewDataSource, NSTableViewDelegate>
@property (copy) NSString *source;
@property (copy) NSArray<NSArray<NSString *> *> *rows;
@property (strong) VeinTable *table;
@end

@implementation VeinList

- (instancetype)initWithRowHeight:(CGFloat)height
{
    self = [super initWithFrame:NSZeroRect];
    self.rows = @[];
    self.table = [VeinTable new];
    self.table.rowHeight = height;
    self.table.headerView = nil;
    self.table.style = NSTableViewStylePlain;
    self.table.backgroundColor = NSColor.clearColor;
    self.table.intercellSpacing = NSMakeSize(0, 2);
    self.table.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    [self.table addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"row"]];
    self.table.dataSource = self;
    self.table.delegate = self;
    [self.table registerForDraggedTypes:@[ row_type ]];
    self.table.target = self;
    self.table.action = @selector(clicked:);
    self.documentView = self.table;
    self.drawsBackground = NO;
    self.hasVerticalScroller = YES;
    self.autohidesScrollers = YES;
    return self;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return self.rows.count; }

- (NSTableRowView *)tableView:(NSTableView *)table rowViewForRow:(NSInteger)row { return [VeinRow new]; }

static NSTextField *label(CGFloat size, NSColor *color, NSRect frame, NSAutoresizingMaskOptions mask)
{
    NSTextField *field = [NSTextField labelWithString:@""];
    field.font = [NSFont systemFontOfSize:size];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    field.frame = frame;
    field.autoresizingMask = mask;
    return field;
}

// A row is: title, detail, flags. Flags: "x" has a close button, "d" is dimmed.
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
    NSArray<NSString *> *cells = self.rows[row];
    NSString *flags = cells[2];
    BOOL closable = [flags containsString:@"x"];
    BOOL dimmed = [flags containsString:@"d"];
    CGFloat width = column.width, height = table.rowHeight;
    NSTableCellView *cell = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, width, height)];

    CGFloat detail_width = cells[1].length ? width * 0.45 : 0;
    CGFloat right = closable ? 34 : 14;
    NSTextField *title = label(13, dimmed ? NSColor.tertiaryLabelColor : NSColor.labelColor,
                               NSMakeRect(14, (height - 17) / 2, width - 14 - right - detail_width, 17),
                               NSViewWidthSizable);
    title.stringValue = cells[0];
    cell.textField = title;
    [cell addSubview:title];
    if (detail_width) {
        NSTextField *detail = label(11, NSColor.secondaryLabelColor,
                                    NSMakeRect(width - right - detail_width + 8, (height - 14) / 2, detail_width - 8, 14),
                                    NSViewMinXMargin);
        detail.stringValue = cells[1];
        detail.alignment = NSTextAlignmentRight;
        [cell addSubview:detail];
    }
    if (closable) {
        NSButton *close = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close"]
                                             target:self action:@selector(close:)];
        close.bordered = NO;
        close.imageScaling = NSImageScaleProportionallyDown;
        close.contentTintColor = NSColor.tertiaryLabelColor;
        close.frame = NSMakeRect(width - 30, (height - 12) / 2, 12, 12);
        close.autoresizingMask = NSViewMinXMargin;
        [cell addSubview:close];
    }
    cell.toolTip = cells[0];
    return cell;
}

// MARK: Dragging a row to another place in the same list

- (id<NSPasteboardWriting>)tableView:(NSTableView *)table pasteboardWriterForRow:(NSInteger)row
{
    if (![self.rows[row][2] containsString:@"x"]) {
        return nil;
    }
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setString:@(row).stringValue forType:row_type];
    return item;
}

- (NSDragOperation)tableView:(NSTableView *)table validateDrop:(id<NSDraggingInfo>)info proposedRow:(NSInteger)row
       proposedDropOperation:(NSTableViewDropOperation)operation
{
    return info.draggingSource == table && operation == NSTableViewDropAbove ? NSDragOperationMove : NSDragOperationNone;
}

- (BOOL)tableView:(NSTableView *)table acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row
    dropOperation:(NSTableViewDropOperation)operation
{
    NSInteger from = [info.draggingPasteboard stringForType:row_type].integerValue;
    // `row` is a gap between rows; the row itself leaves one when it moves down.
    NSInteger to = row > from ? row - 1 : row;
    vein_push(VeinRowMoved, (__bridge void *)self, from, to, nil, nil);
    return YES;
}

- (void)clicked:(id)sender
{
    if (self.table.clickedRow >= 0) {
        vein_push(VeinRowClicked, (__bridge void *)self, self.table.clickedRow, 0, nil, nil);
    }
}

- (void)close:(NSButton *)sender
{
    NSInteger row = [self.table rowForView:sender];
    if (row >= 0) {
        vein_push(VeinRowClosed, (__bridge void *)self, row, 0, nil, nil);
    }
}

@end

void *vein_new_list(double row_height)
{
    return (__bridge_retained void *)[[VeinList alloc] initWithRowHeight:row_height];
}

// One row per line, its cells separated by tabs. Unchanged rows are left alone.
void vein_set_rows(void *handle, const char *text, int64_t selected)
{
    VeinList *list = (__bridge VeinList *)handle;
    NSString *source = @(text);
    if (![source isEqualToString:list.source]) {
        NSMutableArray *rows = [NSMutableArray new];
        for (NSString *line in [source componentsSeparatedByString:@"\n"]) {
            NSArray *cells = [line componentsSeparatedByString:@"\t"];
            if (cells.count == 3) {
                [rows addObject:cells];
            }
        }
        list.source = source;
        list.rows = rows;
        [list.table reloadData];
    }
    if (selected >= 0 && selected < (int64_t)list.rows.count) {
        [list.table selectRowIndexes:[NSIndexSet indexSetWithIndex:selected] byExtendingSelection:NO];
        [list.table scrollRowToVisible:selected];
    } else {
        [list.table deselectAll:nil];
    }
}
