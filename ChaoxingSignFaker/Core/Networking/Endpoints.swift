import Foundation

enum Endpoints {
    static let login = URL(string: "https://passport2.chaoxing.com/fanyalogin")!
    static let userInfo = URL(string: "https://sso.chaoxing.com/apis/login/userLogin4Uname.do")!
    static let courseList = URL(string: "https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1")!
    static let courseName = URL(string: "https://mooc1-api.chaoxing.com/gas/clazz?fields=name&view=json")!
    static let activityList = URL(string: "https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist?fid=0&showNotStartedActive=0")!
    static let activeInfo = URL(string: "https://mobilelearn.chaoxing.com/v2/apis/active/getPPTActiveInfo")!

    static let preSign = "https://data-xxt.aichaoxing.com/newsign/preSign"
    static let preSignOrigin = "https://mobilelearn.chaoxing.com/newsign/preSign"
    static let analysis = "https://mobilelearn.chaoxing.com/pptSign/analysis?vs=1&DB_STRATEGY=RANDOM"
    static let analysis2 = "https://mobilelearn.chaoxing.com/pptSign/analysis2?DB_STRATEGY=RANDOM"
    static let oldPreSign = "https://mobilelearn.chaoxing.com/sign/preStuSign"
    static let oldSign = "https://mobilelearn.chaoxing.com/sign/stuSignajax"
    static let sign = "https://mobilelearn.chaoxing.com/pptSign/stuSignajax"
    static let signDetail = "https://mobilelearn.chaoxing.com/newsign/signDetail"
    static let gesturePreSign = "https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign"
    static let checkSignCode = "https://mobilelearn.chaoxing.com/widget/sign/pcStuSignController/checkSignCode"

    static let captchaConf = "https://captcha.chaoxing.com/captcha/get/conf"
    static let captchaImage = "https://captcha.chaoxing.com/captcha/get/verification/image"
    static let captchaResult = "https://captcha.chaoxing.com/captcha/check/verification/result"
    static let captchaID = "Qt9FIw9o4pwRjOyqM6yizZBh682qN2TU"

    static let cloudToken = URL(string: "https://pan-yz.chaoxing.com/api/token/uservalid")!
    static let cloudUpload = "https://pan-yz.chaoxing.com/upload?_from=mobilelearn&_token="
    static let sharedImage = "https://p.cldisk.com/star4/%@/origin.jpg"
    static let profileFace = URL(string: "https://mobilelearn.chaoxing.com/v2/apis/sign/collectionfilephotoEnc?DB_STRATEGY=DEFAULT")!
    static let checkFace = "https://mobilelearn.chaoxing.com/pptSign/check-face-result?DB_STRATEGY=PRIMARY_KEY&STRATEGY_PARA=activeId"

    static let imToken = URL(string: "https://a1-vip6.easemob.com/cx-dev/cxstudy/token")!
    static let imGroups = "https://a1-vip6.easemob.com/cx-dev/cxstudy/users/%@/joined_chatgroups?detail=true&version=v3&pagenum=1&pagesize=200"
    static let imRoaming = "https://a1-vip6.easecdn.com/cx-dev/cxstudy/users/%@/messageroaming"
    static let imUserAgent = "Easemob-SDK(Android) 4.9.0.1"
    static let imKey = "SL2(M/eD"

    static let shareURL = "http://cdn.aquamarine5.fun/"
    static let supabase = "https://zpkavhhjdtghljleztpb.supabase.co/rest/v1"
    static let supabaseKey = "sb_publishable_dFuI4bOoYPlDozMXOGKgPg_cCQ0o22B"

    static func url(_ base: String, _ items: [(String, String)]) -> URL {
        PercentCoding.url(base: base, query: items)
    }
}
