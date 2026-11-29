// 跳转华为应用市场「有据」详情页：用于引导用户评分 / 评价。
// 官方 Deep Linking 写法（FAQ "如何拉起应用市场并跳转至应用详情"）：
//   action = ohos.want.action.appdetail，uri = store://appgallery.huawei.com/app/detail?id=<bundleName>
// 说明：华为未开放"直接写评价"的公开接口，这里只能落到应用详情页，由用户点「写评价」完成评分。
import { common, Want } from '@kit.AbilityKit';

const APP_BUNDLE_NAME: string = 'com.youju.app';

export async function openAppGalleryDetail(context: common.UIAbilityContext): Promise<void> {
  const want: Want = {
    action: 'ohos.want.action.appdetail',
    uri: 'store://appgallery.huawei.com/app/detail?id=' + APP_BUNDLE_NAME,
  };
  await context.startAbility(want);
}
