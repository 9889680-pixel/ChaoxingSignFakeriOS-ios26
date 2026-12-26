package org.aquamarine5.brainspark.chaoxingsignfaker.utilities

import android.content.Context
import android.content.pm.PackageInfo
import org.aquamarine5.brainspark.chaoxingsignfaker.datastore.ChaoxingOtherUserSession
import org.aquamarine5.brainspark.chaoxingsignfaker.entity.ChaoxingLocationSignEntity
import java.security.MessageDigest

/** 本地空实现：不接入任何第三方统计 SDK。 */
object UMengHelper {
    fun md5(str: String): String =
        MessageDigest.getInstance("MD5").digest(str.toByteArray()).toHexString()

    fun preInit(context: Context) {}
    fun init(context: Context) {}
    fun profileSignIn(puid: Int, name: String, phoneNumber: String) {}
    fun profileSignOff() {}
    fun onLoginEvent(context: Context, phoneNumber: String) {}
    fun onIllegalChannelEvent(context: Context, applicationInfo: PackageInfo) {}
    suspend fun onSignGestureEvent(context: Context, name: String, isOtherUser: Boolean = false) {}
    suspend fun onSignCodeEvent(context: Context, name: String, isOtherUser: Boolean = false) {}
    suspend fun onSignLocationEvent(context: Context, postLocationEntity: ChaoxingLocationSignEntity, name: String, isOtherUser: Boolean = false) {}
    suspend fun onSignQRCodeEvent(context: Context, name: String, isOtherUser: Boolean = false) {}
    suspend fun onSignClickEvent(context: Context, name: String, isOtherUser: Boolean = false) {}
    suspend fun onSignPhotoEvent(context: Context, name: String, isOtherUser: Boolean = false) {}
    fun onAccountOtherUserAddEvent(context: Context, userEntity: ChaoxingOtherUserSession) {}
    fun onGotoSponsorWechatEvent(context: Context, name: String) {}
}
