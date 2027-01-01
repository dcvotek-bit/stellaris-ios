// Kısa video: Unity'den gelen BGRA kareler → AVAssetWriter → H.264 mp4 (ses yok). Ana kopya: lockie/Tools/paylas.
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include <atomic>

static std::atomic<int> sState(0), sPending(0), sSession(0);   // durum: 0 boş, 1 kayıt, 2 tamamlanıyor, 3 hazır, 4 hata
static AVAssetWriter* sWriter = nil;                          // yalnız sQueue içinde kullanılır
static AVAssetWriterInput* sInput = nil;
static AVAssetWriterInputPixelBufferAdaptor* sAdaptor = nil;
static int sW = 0, sH = 0, sLastMs = -1;

static dispatch_queue_t Queue()
{
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.zorbiq.clip", DISPATCH_QUEUE_SERIAL); });
    return q;
}

extern "C" int ZorbiqClip_State() { return sState.load(); }

extern "C" void ZorbiqClip_Cancel()
{
    sSession++;
    sState = 0;
    dispatch_async(Queue(), ^{
        if (sWriter != nil && sWriter.status == AVAssetWriterStatusWriting) [sWriter cancelWriting];
        sWriter = nil; sInput = nil; sAdaptor = nil;
    });
}

extern "C" int ZorbiqClip_Start(const char* path, int w, int h)
{
    if (path == NULL) return 0;
    NSString* p = [NSString stringWithUTF8String:path];
    int session = ++sSession;
    sW = w; sH = h; sPending = 0;
    sState = 1;
    dispatch_async(Queue(), ^{
        if (session != sSession.load()) return;
        if (sWriter != nil && sWriter.status == AVAssetWriterStatusWriting) [sWriter cancelWriting];
        [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
        NSError* err = nil;
        AVAssetWriter* writer = [[AVAssetWriter alloc] initWithURL:[NSURL fileURLWithPath:p] fileType:AVFileTypeMPEG4 error:&err];
        NSDictionary* settings = @{ AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(w), AVVideoHeightKey: @(h),
            AVVideoCompressionPropertiesKey: @{ AVVideoAverageBitRateKey: @(5000000), AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel } };
        AVAssetWriterInput* input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
        input.expectsMediaDataInRealTime = YES;
        AVAssetWriterInputPixelBufferAdaptor* adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
            sourcePixelBufferAttributes:@{ (NSString*)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
                (NSString*)kCVPixelBufferWidthKey: @(w), (NSString*)kCVPixelBufferHeightKey: @(h), (NSString*)kCVPixelBufferIOSurfacePropertiesKey: @{} }];
        if (writer == nil || ![writer canAddInput:input]) { sState = 4; return; }
        [writer addInput:input];
        if (![writer startWriting]) { sState = 4; return; }
        [writer startSessionAtSourceTime:kCMTimeZero];
        sWriter = writer; sInput = input; sAdaptor = adaptor; sLastMs = -1;
    });
    return 1;
}

/// Kare hemen kopyalanır (Unity belleği çağrıdan sonra geçersiz); satırlar alttan üste geldiği için çevrilir.
extern "C" void ZorbiqClip_Frame(const void* bgra, int length, int ms)
{
    if (bgra == NULL || sState.load() != 1 || sPending.load() >= 3 || length < sW * sH * 4) return;
    CVPixelBufferRef buffer = NULL;
    NSDictionary* attrs = @{ (NSString*)kCVPixelBufferIOSurfacePropertiesKey: @{} };
    if (CVPixelBufferCreate(kCFAllocatorDefault, sW, sH, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)attrs, &buffer) != kCVReturnSuccess) return;
    CVPixelBufferLockBaseAddress(buffer, 0);
    uint8_t* dst = (uint8_t*)CVPixelBufferGetBaseAddress(buffer);
    size_t stride = CVPixelBufferGetBytesPerRow(buffer), row = (size_t)sW * 4;
    const uint8_t* src = (const uint8_t*)bgra;
    for (int y = 0; y < sH; y++) memcpy(dst + y * stride, src + (size_t)(sH - 1 - y) * row, row);
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    int session = sSession.load();
    sPending++;
    dispatch_async(Queue(), ^{
        if (session == sSession.load())
        {
            if (sWriter != nil && sWriter.status == AVAssetWriterStatusWriting && ms > sLastMs && sInput.readyForMoreMediaData)
            {
                if ([sAdaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(ms, 1000)]) sLastMs = ms;
                else sState = 4;
            }
            else if (sWriter != nil && sWriter.status == AVAssetWriterStatusFailed) sState = 4;
            sPending--;
        }
        CVPixelBufferRelease(buffer);
    });
}

extern "C" void ZorbiqClip_Finish()
{
    if (sState.load() != 1) return;
    sState = 2;
    int session = sSession.load();
    dispatch_async(Queue(), ^{
        if (session != sSession.load()) return;
        AVAssetWriter* writer = sWriter;
        if (writer == nil || writer.status != AVAssetWriterStatusWriting) { sState = 4; return; }
        [sInput markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            if (session == sSession.load()) sState = writer.status == AVAssetWriterStatusCompleted ? 3 : 4;
        }];
    });
}
