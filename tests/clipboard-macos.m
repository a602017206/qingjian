#import "../src-tauri/src/clipboard.m"
#include <assert.h>

int main(void) {
    @autoreleasepool {
        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        assert(board && board != NSPasteboard.generalPasteboard);
        [board clearContents];
        assert([board setString:@"轻笺隔离样本" forType:NSPasteboardTypeString]);
        assert([readItem(board,nil)[@"text"] isEqual:@"轻笺隔离样本"]);
        [board setString:@"1" forType:privateType];
        assert(!readItem(board,nil));
        assert(writeItem(board,@{@"text":@"普通内容"}));
        assert([[board stringForType:NSPasteboardTypeString] isEqual:@"普通内容"]);
        assert(!readItem(board,nil));
        NSData *image = [[NSData alloc] initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=" options:0];
        [board clearContents];
        assert([board setData:image forType:NSPasteboardTypePNG]);
        NSDictionary *item = readItem(board,nil);
        assert([item[@"image"] hasPrefix:@"data:image/png;base64,"]);
        assert(writeItem(board,item));
        assert([[board dataForType:NSPasteboardTypePNG] isEqual:image]);
        NSArray *paths=@[@"/tmp/示例文档.txt",@"/tmp/换行\n文件.pdf"];
        assert(writeItem(board,@{@"files":paths,@"text":@"示例"}));
        NSArray *urls = [board readObjectsForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
        assert([[urls valueForKey:@"path"] isEqual:paths]);
        [board releaseGlobally];
        if (NSClassFromString(@"VNRecognizeTextRequest")) {
            NSImage *sample = [[NSImage alloc] initWithSize:NSMakeSize(840,160)];
            [sample lockFocus];
            [NSColor.whiteColor setFill];
            NSRectFill(NSMakeRect(0,0,840,160));
            [@"Qingjian 2026" drawAtPoint:NSMakePoint(40,38) withAttributes:@{
                NSFontAttributeName:[NSFont systemFontOfSize:64],
                NSForegroundColorAttributeName:NSColor.blackColor
            }];
            [sample unlockFocus];
            NSBitmapImageRep *bitmap = [NSBitmapImageRep imageRepWithData:sample.TIFFRepresentation];
            NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *src = [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]];
            assert([recognize(src)[@"text"] containsString:@"2026"]);
            puts("本机图片文字识别通过");
        }
        puts("隔离剪贴板的文件路径、读写、图片往返、机密标记与自身回写过滤通过");
    }
    return 0;
}
