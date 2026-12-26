// SPDX-License-Identifier: GPL-3.0-or-later
// Self-test probe run inside booted iOS to verify:
// 1. idroid-anisetted live GSA Anisette & SAP-200 Mescal signing on 127.0.0.1:6969
// 2. AKAnisetteProvisioningController end-to-end through akd without -43004/-8004
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

@interface AKAnisetteProvisioningController : NSObject
- (id)anisetteDataWithError:(NSError **)error;
@end

static void sync_get(FILE *fp, NSString *urlStr) {
  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  NSURL *u = [NSURL URLWithString:urlStr];
  [[[NSURLSession sharedSession] dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
    long st = [r isKindOfClass:[NSHTTPURLResponse class]] ? (long)[(NSHTTPURLResponse *)r statusCode] : 0;
    NSString *s = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"";
    fprintf(fp, "[selftest] GET %s -> HTTP %ld err=%s body=%s\n",
            urlStr.UTF8String, st, e ? e.localizedDescription.UTF8String : "nil", s.UTF8String ?: "");
    fflush(fp);
    dispatch_semaphore_signal(sem);
  }] resume];
  dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC));
}

static void sync_post_sap(FILE *fp) {
  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"http://127.0.0.1:6969/v1/mescal-sign"]];
  req.HTTPMethod = @"POST";
  req.HTTPBody = [@"test-storefront-payload" dataUsingEncoding:NSUTF8StringEncoding];
  [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
    long st = [r isKindOfClass:[NSHTTPURLResponse class]] ? (long)[(NSHTTPURLResponse *)r statusCode] : 0;
    fprintf(fp, "[selftest] POST /v1/mescal-sign -> HTTP %ld sig_bytes=%lu err=%s\n",
            st, (unsigned long)d.length, e ? e.localizedDescription.UTF8String : "nil");
    fflush(fp);
    dispatch_semaphore_signal(sem);
  }] resume];
  dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC));
}

static BOOL health_get(NSString *urlStr) {
  dispatch_semaphore_t sem = dispatch_semaphore_create(0);
  __block BOOL ok = NO;
  NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
  config.timeoutIntervalForRequest = 4;
  config.timeoutIntervalForResource = 5;
  NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
  NSURLSessionDataTask *task = [session dataTaskWithURL:[NSURL URLWithString:urlStr]
      completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
    (void)data;
    long status = [response isKindOfClass:[NSHTTPURLResponse class]]
        ? (long)[(NSHTTPURLResponse *)response statusCode] : 0;
    ok = !error && status == 200;
    fprintf(stdout, "[health] %s HTTP=%ld error=%ld\n", urlStr.UTF8String, status, (long)error.code);
    dispatch_semaphore_signal(sem);
  }];
  [task resume];
  BOOL finished = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC)) == 0;
  [task cancel];
  [session invalidateAndCancel];
  return finished && ok;
}

static int native_auth_check(void) {
  fprintf(stdout, "[native-auth] uid=%u\n", getuid());
  fflush(stdout);
  if (!dlopen("/System/Library/PrivateFrameworks/AuthKit.framework/AuthKit", RTLD_NOW)) {
    fprintf(stderr, "[native-auth] AuthKit unavailable\n");
    return 1;
  }
  Class cls = NSClassFromString(@"AKAnisetteProvisioningController");
  if (![cls instancesRespondToSelector:@selector(anisetteDataWithError:)]) {
    fprintf(stderr, "[native-auth] provisioning controller unavailable\n");
    return 1;
  }
  NSError *error = nil;
  id data = [[[cls alloc] init] anisetteDataWithError:&error];
  BOOL ok = data != nil && error == nil;
  fprintf(stdout, "[native-auth] data=%s\n", data ? "available" : "unavailable");
  for (unsigned depth = 0; error && depth < 8; ++depth) {
    fprintf(stdout, "[native-auth] domain=%s code=%ld\n", error.domain.UTF8String, (long)error.code);
    id underlying = error.userInfo[NSUnderlyingErrorKey];
    error = [underlying isKindOfClass:[NSError class]] ? underlying : nil;
  }
  return ok ? 0 : 1;
}

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc == 2 && strcmp(argv[1], "--native-auth-check") == 0) {
      return native_auth_check();
    }
    if (argc == 2 && strcmp(argv[1], "--health-only") == 0) {
      BOOL anisette = health_get(@"http://127.0.0.1:6969/health");
      BOOL nac = health_get(@"http://127.0.0.1:19836/health");
      return anisette && nac ? 0 : 1;
    }
    if (argc != 1) {
      fprintf(stderr, "usage: %s [--health-only|--native-auth-check]\n", argv[0]);
      return 64;
    }
    FILE *fp = fopen("/var/jb/tmp/auth-selftest.log", "a");
    if (!fp) fp = stderr;
    fprintf(fp, "[selftest] start pid=%d\n", getpid());
    fflush(fp);

    sync_get(fp, @"http://127.0.0.1:6969/health");
    sync_get(fp, @"http://127.0.0.1:6969/v1/anisette");
    sync_get(fp, @"http://127.0.0.1:6969/store");
    sync_get(fp, @"http://127.0.0.1:6969/v1/kbsync?dsid=123456789");
    sync_post_sap(fp);

    void *h = dlopen("/System/Library/PrivateFrameworks/AuthKit.framework/AuthKit", RTLD_NOW);
    if (!h) {
      fprintf(fp, "[selftest] dlopen AuthKit failed: %s\n", dlerror());
    } else {
      Class cls = NSClassFromString(@"AKAnisetteProvisioningController");
      AKAnisetteProvisioningController *ctrl = [[cls alloc] init];
      NSError *err = nil;
      id data = [ctrl anisetteDataWithError:&err];
      fprintf(fp, "[selftest] AKAnisetteProvisioningController -> data=%s err=%s\n",
              data ? [[data description] UTF8String] : "(null)",
              err ? [[err description] UTF8String] : "(nil)");
    }
    fflush(fp);
    if (fp != stderr) fclose(fp);
  }
  return 0;
}
