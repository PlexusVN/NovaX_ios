import Foundation

enum CounterCheckError: Error { case failed(String) }
@main struct RequestCounterFloorSelfCheck {
    static var checks=0
    static func require(_ condition: @autoclosure () throws -> Bool,_ text:String) throws {
        guard try condition() else { throw CounterCheckError.failed(text) }; checks += 1
    }
    static func main() throws {
        let service=RequestProofService.shared
        try service.advanceCounter(fromServerValue:NSNumber(value:500))
        try require(try service.nextCounter()==501,"lost local counter must start above authenticated server floor")
        try service.advanceCounter(fromServerValue:NSNumber(value:1))
        try require(try service.nextCounter()==502,"stale floor cannot lower memory or durable counter")
        CounterFixture.value=Data("700".utf8)
        try service.advanceCounter(fromServerValue:NSNumber(value:600))
        try require(try service.nextCounter()==701,"higher saved counter survives server floor")
        for invalid:Any in [true,"1000",-1,0.5,Double.infinity,9_007_199_254_740_991.0] {
            do {
                try service.advanceCounter(fromServerValue:invalid)
                throw CounterCheckError.failed("invalid floor admitted")
            } catch is DeviceIdentityError { checks += 1 }
        }
        CounterFixture.writeStatus = -25308
        do {
            try service.advanceCounter(fromServerValue:NSNumber(value:1000))
            throw CounterCheckError.failed("failed durable floor write admitted")
        } catch DeviceIdentityError.keychain(-25308) { checks += 1 }
        CounterFixture.writeStatus=0
        try require(try service.nextCounter()==702,"failed write must not advance the in-memory counter")
        try service.advanceCounter(fromServerValue:nil)
        try require(try service.nextCounter()==703,"pre-upgrade server omission cannot reset counter")
        CounterFixture.value=Data("damaged-counter".utf8)
        do {
            _ = try service.nextCounter()
            throw CounterCheckError.failed("ordinary request silently repaired corrupt counter")
        } catch DeviceIdentityError.invalidIdentity { checks += 1 }
        try service.advanceCounter(fromServerValue:NSNumber(value:1000))
        try require(try service.nextCounter()==1001,
                    "authenticated enrollment floor must repair corrupt counter without a recovery loop")
        print("[PASS] \(checks) actual proof-counter floor/durability checks")
    }
}
