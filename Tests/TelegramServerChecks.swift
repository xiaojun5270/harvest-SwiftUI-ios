import Foundation

@main
struct TelegramServerChecks {
    static func main() throws {
        let api = try TelegramServerAPI(address: "http://192.168.9.107:8787/docs/", token: "sample-token")
        precondition(api.address == "http://192.168.9.107:8787")
        let routedAPI = try TelegramServerAPI(address: "https://example.test/tg/api-docs", token: "sample-token")
        precondition(routedAPI.address == "https://example.test/tg")
        let integratedAPI = try TelegramServerAPI(address: "http://192.168.9.107:5174/tg-checkin/", token: "", allowsEmptyToken: true)
        precondition(integratedAPI.address == "http://192.168.9.107:5174")
        precondition((try? TelegramServerAPI(address: "http://192.168.9.107:5174", token: "")) == nil)
        precondition((try? TelegramServerAPI(address: "https://someone@example.test", token: "sample-token")) == nil)

        let discoveryJSON = """
        [{"peer_id":5500000001,"name":"示例","username":"example_bot","avatar_id":9223372036854775801},
         {"peer_id":2,"name":"旧接口","username":"legacy_bot"}]
        """
        let discovered = try JSONDecoder().decode([TelegramDiscoveredBot].self, from: Data(discoveryJSON.utf8))
        precondition(discovered[0].avatarPath == "telegram/bots/5500000001/avatar/9223372036854775801")
        precondition(discovered[1].avatarPath == nil)

        let botJSON = """
        {"id":4,"name":"示例","username":"example_bot","commands":["/start","签到"],"enabled":true,
         "schedule":"08:00","weekdays":[1,7],"success_keywords":[],"failure_keywords":[],"press_panel":true,
         "panel_keywords":["签到"],"timeout_seconds":30,"retry_count":1}
        """
        let bot = try JSONDecoder().decode(TelegramServerBot.self, from: Data(botJSON.utf8))
        precondition(bot.id == 4 && bot.commands == ["/start", "签到"] && bot.schedule == "08:00")
        precondition(bot.weekdays.map(TelegramServerBot.appWeekday) == [2, 1])
        for day in 1...7 {
            precondition(TelegramServerBot.appWeekday(TelegramServerBot.serverWeekday(day)) == day)
        }
        let jobJSON = """
        {"id":7,"bot_id":4,"username":"example_bot","trigger":"scheduled","state":"queued",
         "created_at":"2026-12-05T00:00:00+00:00","started_at":null,"finished_at":null,"result":{}}
        """
        let job = try JSONDecoder().decode(TelegramServerJob.self, from: Data(jobJSON.utf8))
        precondition(job.id == 7 && job.botID == 4 && job.isActive && job.result.replies == nil)
        let finishedJSON = """
        {"id":7,"bot_id":4,"username":"example_bot","trigger":"scheduled","state":"success",
         "created_at":"2026-12-05T00:00:00+00:00","started_at":"2026-12-05T00:00:00+00:00",
         "finished_at":"2026-12-05T00:00:03+00:00",
         "result":{"replies":[{"command":"签到","response":"签到成功","state":"success"}],"notification":"sent"}}
        """
        let finished = try JSONDecoder().decode(TelegramServerJob.self, from: Data(finishedJSON.utf8))
        precondition(!finished.isActive && finished.result.replies?.first?.response == "签到成功")
        print("TG 签到服务地址、星期转换和任务结构检查通过")
    }
}
