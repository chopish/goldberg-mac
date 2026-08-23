// Minimal end-to-end exercise of the Goldberg libsteam_api.dylib on macOS.
// Run via run.sh (which stages the dylib + steam_appid.txt next to the binary).
#include "steam/steam_api.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <thread>
#include <chrono>

static int failures = 0;

static void check(bool ok, const char *what)
{
    std::printf("[%s] %s\n", ok ? " OK " : "FAIL", what);
    if (!ok) ++failures;
}

// pump callbacks for a little while so async results (stats etc.) can arrive
static void pump_callbacks(int ms)
{
    auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(ms);
    while (std::chrono::steady_clock::now() < deadline) {
        SteamAPI_RunCallbacks();
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    }
}

int main(int argc, char **argv)
{
    const bool verify_mode = (argc > 1 && std::strcmp(argv[1], "--verify") == 0);

    // ---- init (the legacy path used by the vast majority of games) ----
    if (!SteamAPI_Init()) {
        std::printf("[FAIL] SteamAPI_Init()\n");
        return 1;
    }
    check(true, "SteamAPI_Init()");

    // ---- app identity / ownership ----
    const AppId_t appid = SteamUtils()->GetAppID();
    std::printf("      AppID = %u\n", appid);
    check(appid != 0, "ISteamUtils::GetAppID()");

    ISteamApps *apps = SteamApps();
    check(apps && apps->BIsSubscribedApp(appid), "ISteamApps::BIsSubscribedApp(self)");
    check(apps && !apps->BIsDlcInstalled(0), "ISteamApps::BIsDlcInstalled(0) == false");
    check(apps && apps->GetCurrentGameLanguage() && *apps->GetCurrentGameLanguage(),
          "ISteamApps::GetCurrentGameLanguage()");

    // ---- persona ----
    ISteamFriends *friends = SteamFriends();
    const char *name = friends ? friends->GetPersonaName() : "";
    std::printf("      persona = '%s'\n", name ? name : "(null)");
    check(name && *name, "ISteamFriends::GetPersonaName()");

    // ---- user stats / achievement persistence ----
    ISteamUserStats *stats = SteamUserStats();
    if (stats) {
        pump_callbacks(300); // stats are synchronized during init on modern SDKs

        constexpr const char *ach = "GOLDBERG_MAC_TEST";
        if (verify_mode) {
            bool achieved = false;
            const bool got = stats->GetAchievement(ach, &achieved);
            std::printf("      GetAchievement('%s') = %s, achieved=%d\n", ach,
                        got ? "true" : "false", achieved);
            check(got && achieved, "achievement survived restart (persistence)");
        } else {
            const bool set_ok = stats->SetAchievement(ach);
            const bool stored = set_ok && stats->StoreStats();
            pump_callbacks(500);
            std::printf("      SetAchievement='%d' StoreStats='%d'\n", set_ok, stored);
            check(set_ok, "ISteamUserStats::SetAchievement()");
            check(stored, "ISteamUserStats::StoreStats()");
        }
    } else {
        check(false, "SteamUserStats()");
    }

    // ---- clean shutdown ----
    SteamAPI_Shutdown();
    check(true, "SteamAPI_Shutdown()");

    std::printf("\n%s (%d failure%s)\n",
                failures == 0 ? "ALL CHECKS PASSED" : "THERE WERE FAILURES",
                failures, failures == 1 ? "" : "s");
    return failures == 0 ? 0 : 1;
}
