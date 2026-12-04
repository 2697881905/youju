// 编辑资料页：修改头像/昵称/简介/性别，复用 updateMe，成功后回写本地并返回。
// 头像通过 PhotoViewPicker 选图 → 压缩 → COS 直传 → updateMe 回写 URL。

import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { ImmersiveSegmentBar, SegmentedItem } from '../design/components/ImmersiveSegmentBar';
import { getCurrentUser, setSession, ensureLogin, getToken, getUserId } from '../utils/auth';
import { updateMe, getUploadSignature, getUserProfile, resolveUploadPutUrl, toStoredMediaRef } from '../services/api';
import { compressAvatar, CompressedImage } from '../utils/image';
import { safeShowToast } from '../utils/toast';
import { barBottomReserve } from '../utils/cardTokens';
import { User, UserProfile } from '../models/types';
import { buildPageTransition } from '../utils/styles';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, GlassTitleRow, GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { ColorTokens } from '../design/tokens/color';
import { MotionCurves, MotionTokens } from '../design/tokens/motion';
import { RadiusTokens } from '../design/tokens/radius';
import { SpaceTokens } from '../design/tokens/space';
import { bumpNavReturnSignal } from '../utils/navReturnSignal';
import { TypeTokens } from '../design/tokens/type';
import { EditableProfilePreview } from '../components/EditableProfilePreview';
import { FrameSheetParams, FrameSheetView } from '../components/FrameSheetView';
import { ComponentContent } from '@kit.ArkUI';
import { fixedThemeBarStyle } from '../utils/systemBar';

// ComponentContent 要求 wrapBuilder 包全局 @Builder（视图本体在 FrameSheetView）
@Builder
function renderFrameSheetWrapper($$: FrameSheetParams): void {
  FrameSheetView({
    avatar: $$.avatar,
    nickname: $$.nickname,
    badge: $$.badge,
    avatarFrame: $$.avatarFrame,
    onClose: $$.onClose,
    onSelect: $$.onSelect,
  })
}

@Entry
@Component
export struct EditProfilePage {
  @State nickname: string = '';
  @State bio: string = '';
  @State selectedGender: string = '1'; // '1'=男 '2'=女 '0'=保密
  // 性别档与全 App 分段栏统一：走 ImmersiveSegmentBar 唯一入口（官方 SegmentButton tab 档
  // + 沉浸光感材质 + CUSTOM 胶囊圆角）。key 直接采用 selectedGender 的值域，index↔key
  // 映射单点维护（GENDER_KEYS）；选中面底色由封装统一给值，不再本页自设。
  private static readonly GENDER_SEGMENTS: SegmentedItem[] = [
    { key: '1', label: '男' },
    { key: '2', label: '女' },
    { key: '0', label: '保密' },
  ];
  private static readonly GENDER_KEYS: string[] = ['1', '2', '0'];
  @State genderIndex: number = 0;
  @State avatar: string = ''; // 当前头像 URL 或 base64 data URI（COS 不可用时降级）
  @State avatarPreview: image.PixelMap | null = null; // 选图后的本地即时预览（不依赖网络/COS）
  @State avatarPending: boolean = false;
  @State uploadingAvatar: boolean = false;
  @State profileBackground: string = '';
  @State profileBackgroundPreview: image.PixelMap | null = null;
  @State profileBackgroundPending: boolean = false;
  @State uploadingProfileBackground: boolean = false;
  @State saving: boolean = false;
  @State saveSucceeded: boolean = false;
  @State backgroundStatus: string = '';
  @State contentPresented: boolean = false;
  @State profileId: number = 0;
  @State followingCount: number = 0;
  @State followerCount: number = 0;
  @State totalLikes: number = 0;
  @State badge: string = ''; // 头像框资格凭据（syncFromServer 拉取）
  @State avatarFrame: string = ''; // 当前佩戴的头像框（'orbital'=创始动效框；''=无框；半页面选择为暂存，随右上角保存统一提交）
  @State framePending: boolean = false; // 框佩戴有未保存的选择
  private originalAvatarFrame: string = '';
  private frameSheetContent: ComponentContent<FrameSheetParams> | null = null; // 命令式半页面（声明式 bindSheet 在本页实测不弹）
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  private entranceTimer: number = 0;
  private saveReturnTimer: number = 0;
  private originalNickname: string = '';
  private originalBio: string = '';
  private originalGender: string = '0';
  private pendingAvatarImage: CompressedImage | null = null;
  private pendingProfileBackgroundImage: CompressedImage | null = null;
  // 交给 HdsNavigation.bindToScrollable，驱动顶栏渐变模糊
  private pageScroller: Scroller = new Scroller();

  // 离开本页（返回入口页）时自增返回信号：宿主图标在可见状态下反向复位。
  // 必须用 onPageHide——进入页时发信号会让宿主在不可见期间消费掉复位与动画。
  onPageHide(): void {
    bumpNavReturnSignal();
  }

  aboutToAppear(): void {
    // 登录闸门：编辑资料只对自己有意义，未登录进来是一张空表单（保存必然 401）。
    // 用 replaceUrl 把本页从路由栈里替换掉 —— 取消登录返回时落到**入口页**（我的页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    const u: User | null = getCurrentUser();
    if (u) {
      this.nickname = u.nickname ?? '';
      this.bio = u.bio ?? '';
      this.selectedGender = u.gender ? String(u.gender) : '0';
      const genderIdx: number = EditProfilePage.GENDER_KEYS.indexOf(this.selectedGender);
      this.genderIndex = genderIdx >= 0 ? genderIdx : 2;
      this.avatar = u.avatar ?? '';
      this.profileBackground = u.profileBackground ?? '';
      this.profileId = u.id ?? 0;
      this.badge = u.badge ?? '';
      this.avatarFrame = u.avatarFrame ?? '';
    }
    this.captureTextBaseline();
    // 旧安装包本地从未存过 bio/gender，打开时从后端补全，避免再次手动重填
    this.syncFromServer();
    this.contentPresented = false;
    this.entranceTimer = setTimeout((): void => {
      this.getUIContext().animateTo({ duration: MotionTokens.container, curve: MotionCurves.emphasized }, () => {
        this.contentPresented = true;
      });
      this.entranceTimer = 0;
    }, MotionTokens.instant) as number;
  }

  aboutToDisappear(): void {
    if (this.entranceTimer !== 0) {
      clearTimeout(this.entranceTimer);
      this.entranceTimer = 0;
    }
    if (this.saveReturnTimer !== 0) {
      clearTimeout(this.saveReturnTimer);
      this.saveReturnTimer = 0;
    }
  }

  private failureMessage(error: Error): string {
    if (error.message.length > 0) {
      return error.message;
    }
    return '请稍后重试';
  }

  private captureTextBaseline(): void {
    this.originalNickname = this.nickname;
    this.originalBio = this.bio;
    this.originalGender = this.selectedGender;
    this.originalAvatarFrame = this.avatarFrame;
  }

  private hasUnsavedChanges(): boolean {
    return this.nickname !== this.originalNickname || this.bio !== this.originalBio || this.selectedGender !== this.originalGender ||
      this.avatarPending || this.profileBackgroundPending || this.framePending ||
      this.avatarFrame !== this.originalAvatarFrame;
  }

  private onBack(): void {
    if (!this.hasUnsavedChanges()) {
      this.getUIContext().getRouter().back();
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '放弃未保存的修改？',
      message: '资料和待保存的头像、背景图都不会保留。',
      primaryButton: { value: '继续编辑', action: (): void => {} },
      secondaryButton: { value: '放弃修改', action: (): void => { this.getUIContext().getRouter().back(); } },
    });
  }

  // 从后端拉取最新资料补全 bio/gender（网络失败则保留本地缓存，不阻断编辑）
  private async syncFromServer(): Promise<void> {
    const u: User | null = getCurrentUser();
    const id: number = u?.id ?? 0;
    if (id === 0) {
      return;
    }
    try {
      const p: UserProfile = await getUserProfile(id);
      this.bio = p.bio ?? this.bio;
      this.selectedGender = p.gender ? String(p.gender) : '0';
      const genderIdx: number = EditProfilePage.GENDER_KEYS.indexOf(this.selectedGender);
      this.genderIndex = genderIdx >= 0 ? genderIdx : 2;
      this.profileBackground = p.profileBackground ?? this.profileBackground;
      this.profileId = p.id;
      this.followingCount = p.followingCount;
      this.followerCount = p.followerCount;
      this.totalLikes = p.totalLikes;
      this.badge = p.badge ?? '';
      this.avatarFrame = p.avatarFrame ?? '';
      // 同步回本地 session，避免下次再走网络
      const cur: User | null = getCurrentUser();
      if (cur) {
        const next: User = {
          id: cur.id,
          nickname: cur.nickname,
          avatar: cur.avatar,
          profileBackground: this.profileBackground,
          bio: this.bio,
          gender: p.gender ?? undefined,
          isAdmin: cur.isAdmin,
          badge: p.badge ?? undefined,
          avatarFrame: p.avatarFrame ?? undefined,
        };
        setSession(getToken(), next);
      }
      this.captureTextBaseline();
    } catch (e) {
      // 网络失败：保留本地缓存值，不阻断编辑
    }
  }

  // 选择头像只更新本地预览，真正上传留给右上角的保存操作。
  private async onPickAvatar(): Promise<void> {
    if (this.uploadingAvatar || this.saving) return;
    const u: User | null = await ensureLogin();
    if (!u) {
      return;
    }
    let uris: string[] = [];
    try {
      const ph = new photoAccessHelper.PhotoViewPicker();
      const res = await ph.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1,
      });
      uris = res.photoUris ?? [];
    } catch (e) {
      return;
    }
    if (uris.length === 0) {
      return;
    }
    try {
      this.pendingAvatarImage = await compressAvatar(uris[0]);
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '图片处理失败：' + (e as Error).message });
      return;
    }
    this.avatarPreview = this.pendingAvatarImage.preview;
    this.avatarPending = true;
  }

  // 背景图同样只暂存预览，防止用户在保存前就覆盖已发布的资料。
  private async onPickProfileBackground(): Promise<void> {
    if (this.uploadingProfileBackground || this.saving) return;
    const u: User | null = await ensureLogin();
    if (!u) {
      return;
    }
    let uris: string[] = [];
    try {
      const ph = new photoAccessHelper.PhotoViewPicker();
      const res = await ph.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1,
      });
      uris = res.photoUris ?? [];
    } catch (e) {
      return;
    }
    if (uris.length === 0) {
      return;
    }
    try {
      this.pendingProfileBackgroundImage = await compressAvatar(uris[0], 1440);
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '图片处理失败：' + (e as Error).message });
      return;
    }
    this.profileBackgroundPreview = this.pendingProfileBackgroundImage.preview;
    this.profileBackgroundPending = true;
    this.backgroundStatus = '待保存';
  }

  private async uploadImage(compressed: CompressedImage, folder: 'avatars' | 'backgrounds'): Promise<string> {
    const signature = await getUploadSignature('image/jpeg', folder);
    await this.putBinary(resolveUploadPutUrl(signature), compressed.bytes, signature.contentType);
    return toStoredMediaRef(signature);
  }

  // 直传二进制到预签名 URL（复制自 ImagePicker）
  private putBinary(url: string, data: ArrayBuffer, contentType: string): Promise<void> {
    return new Promise((resolve, reject) => {
      const req = http.createHttp();
      const header: Record<string, string> = { 'Content-Type': contentType };
      req.request(url, {
        method: http.RequestMethod.PUT,
        header: header,
        extraData: data,
        connectTimeout: 10000,
        readTimeout: 20000,
      }, (err: Error | null, resp: http.HttpResponse) => {
        req.destroy();
        if (err) { reject(err); return; }
        if (resp.responseCode >= 200 && resp.responseCode < 300) { resolve(); }
        else { reject(new Error('上传失败 HTTP ' + resp.responseCode)); }
      });
    });
  }

  // 前端校验：昵称 1-20 字、简介 ≤100 字
  private valid(): boolean {
    const n = this.nickname.trim();
    if (n.length < 1 || n.length > 20) {
      return false;
    }
    if (this.bio.length > 100) {
      return false;
    }
    return true;
  }

  // 保存时统一上传暂存的头像/背景图，再用一次 updateMe 提交所有资料。
  async onSave(): Promise<void> {
    if (this.saving) {
      return;
    }
    if (!this.valid()) {
      safeShowToast(this.getUIContext(), { message: '昵称 1-20 字、简介不超过 100 字' });
      return;
    }
    this.saving = true;
    this.saveSucceeded = false;
    try {
      let nextAvatar: string = this.avatar;
      let nextProfileBackground: string = this.profileBackground;
      if (this.pendingAvatarImage !== null) {
        this.uploadingAvatar = true;
        nextAvatar = await this.uploadImage(this.pendingAvatarImage, 'avatars');
      }
      if (this.pendingProfileBackgroundImage !== null) {
        this.uploadingProfileBackground = true;
        nextProfileBackground = await this.uploadImage(this.pendingProfileBackgroundImage, 'backgrounds');
      }
      const updated: User = await updateMe({
        nickname: this.nickname.trim(),
        bio: this.bio,
        // 保密必须显式发送 null；undefined 会被后端当作“不要更新”。
        gender: this.selectedGender === '0' ? null : parseInt(this.selectedGender),
        avatar: this.avatarPending ? nextAvatar : undefined,
        profileBackground: this.profileBackgroundPending ? nextProfileBackground : undefined,
        // 头像框佩戴：半页面选择后随保存统一提交；null=摘框
        avatarFrame: this.framePending ? (this.avatarFrame === '' ? null : this.avatarFrame) : undefined,
      });
      // 合并回写本地（token 不变，仅刷新昵称/简介等字段）
      const cur: User | null = getCurrentUser();
      const merged: User = {
        id: updated.id ?? cur?.id,
        nickname: updated.nickname ?? this.nickname.trim(),
        avatar: updated.avatar ?? nextAvatar,
        profileBackground: updated.profileBackground ?? nextProfileBackground,
        gender: this.selectedGender === '0' ? undefined : (updated.gender ?? cur?.gender),
        bio: updated.bio ?? this.bio,
        isAdmin: updated.isAdmin ?? cur?.isAdmin,
        badge: updated.badge ?? cur?.badge,
        // 摘框必须显式写 ''（不能用 undefined）：?? 回写链会把 undefined 回落到旧佩戴值，
        // 导致「摘框保存成功但主页框还在」（真机实测踩坑）
        avatarFrame: this.framePending ? this.avatarFrame : (updated.avatarFrame ?? cur?.avatarFrame ?? ''),
      };
      const token: string = (AppStorage.get<string>('authToken') ?? '') as string;
      setSession(token, merged);
      this.nickname = merged.nickname ?? this.nickname.trim();
      this.bio = merged.bio ?? this.bio;
      this.avatar = merged.avatar ?? nextAvatar;
      this.profileBackground = merged.profileBackground ?? nextProfileBackground;
      this.avatarPreview = null;
      this.profileBackgroundPreview = null;
      this.pendingAvatarImage = null;
      this.pendingProfileBackgroundImage = null;
      this.avatarPending = false;
      this.profileBackgroundPending = false;
      this.framePending = false;
      this.backgroundStatus = '';
      this.captureTextBaseline();
      this.saveSucceeded = true;
      // 让按钮自身完成一次可见确认后再返回，避免保存成功只剩瞬时 Toast。
      this.saveReturnTimer = setTimeout((): void => {
        this.getUIContext().getRouter().back();
        this.saveReturnTimer = 0;
      }, MotionTokens.container) as number;
    } catch (e) {
      this.backgroundStatus = this.profileBackgroundPending ? '保存失败' : this.backgroundStatus;
      safeShowToast(this.getUIContext(), { message: '保存失败：' + this.failureMessage(e) });
    } finally {
      this.uploadingAvatar = false;
      this.uploadingProfileBackground = false;
      this.saving = false;
    }
  }

  // 标题栏：官方 40vp 玻璃返回键 + stackBuilder 标题行（右侧「保存」动作经 actions 插槽原样保留）。
  // 返回仍走原 onBack（未保存变更时先弹放弃确认）。
  private editProfileTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.onBack(); },
      stackBuilder: (): void => { this.editProfileTitleRow(); },
    });
  }

  // 标题行：标题居中样板收敛进 GlassTitleRow；右侧「保存/保存中/已保存」动作经 actions 插槽逐字保留。
  @Builder
  editProfileTitleRow(): void {
    GlassTitleRow({
      title: '编辑资料',
      hasActions: true,
      actions: (): void => { this.saveActionText(); },
    })
  }

  @Builder
  saveActionText(): void {
    Text(this.saving ? '保存中' : (this.saveSucceeded ? '已保存' : '保存'))
      .fontSize(15).fontFamily($r('app.string.font_family'))
      .fontColor(this.saving ? ColorTokens.secondary : (this.saveSucceeded ? ColorTokens.success : (this.hasUnsavedChanges() ? ColorTokens.brand : ColorTokens.tertiary)))
      .width(56)
      .textAlign(TextAlign.Center)
      .scale({ x: this.saveSucceeded ? MotionTokens.successScale : 1, y: this.saveSucceeded ? MotionTokens.successScale : 1 })
      .animation({ duration: MotionTokens.emphasis, curve: MotionCurves.springSoft })
      .opacity(this.saving || this.saveSucceeded || this.hasUnsavedChanges() ? 1 : 0.45)
      .onClick(() => { if (this.hasUnsavedChanges()) { this.onSave(); } })
      // 原标题行 Row 的 padding(right sm) 由 actions 行接管：GlassTitleRow 的 actions 行无内边距，
      // 用右 margin 保住保存钮距屏右缘 12vp 的原位。
      .margin({ right: SpaceTokens.sm })
  }

  // ===== 更换头像框半页面（命令式 openBindSheet）：佩戴态存服务端 avatarFrame，badge 仅作资格 =====
  // 声明式 bindSheet 挂本页（@Entry + HdsNavigation 场景）实测不弹（onAppear 不触发，
  // 换挂内层 Column / HdsNavigation 根 / 内置 Stack 根均无效），故走 ComponentContent 命令式。

  // 半页面选款：仅暂存到本地态（资料卡即时试戴），随右上角「保存」统一提交
  private selectFrame(kind: string | null): void {
    this.avatarFrame = kind ?? '';
    this.framePending = true; // 按钮转亮，随右上角「保存」统一提交
  }

  private openFrameSheet(): void {
    // 防御：上一次的 content 若未清理（用户下拉关闭不走路由关闭），残留会导致
    // 下一次 openBindSheet 静默失败（真机实测：首次能弹、二次起永远弹不出）
    if (this.frameSheetContent !== null) {
      this.getUIContext().closeBindSheet(this.frameSheetContent);
      this.frameSheetContent.dispose();
      this.frameSheetContent = null;
    }
    const params = new FrameSheetParams();
    params.avatar = this.avatar;
    params.nickname = this.nickname;
    params.badge = this.badge;
    params.avatarFrame = this.avatarFrame;
    params.onClose = (): void => { this.closeFrameSheet(); };
    params.onSelect = (frame: string): void => { this.selectFrame(frame === '' ? null : frame); };
    this.frameSheetContent = new ComponentContent(this.getUIContext(), wrapBuilder(renderFrameSheetWrapper), params);
    console.info('[FrameSheet] openBindSheet calling');
    this.getUIContext().openBindSheet(this.frameSheetContent, {
      height: 430,
      showClose: true,
      // 下拉/关闭按钮关闭后立即释放 content，保证下一次能正常弹出
      onDisappear: (): void => {
        if (this.frameSheetContent !== null) {
          this.frameSheetContent.dispose();
          this.frameSheetContent = null;
        }
      },
    }).then((): void => {
      console.info('[FrameSheet] openBindSheet resolved');
    }).catch((e: Error): void => {
      console.info('[FrameSheet] openBindSheet REJECTED: ' + e.message);
    });
  }

  private closeFrameSheet(): void {
    if (this.frameSheetContent !== null) {
      this.getUIContext().closeBindSheet(this.frameSheetContent);
      this.frameSheetContent.dispose();
      this.frameSheetContent = null;
    }
  }

    build() {
    Stack() {
    HdsNavigation() {
      Column() {
        Scroll(this.pageScroller) {
          Column() {
            // 穿底让位：状态栏 + MINI 栏高（呼吸间距统一交给内容列 padding，避免双层让位）
            GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
            Column({ space: 20 }) {
            // 资料预览也是图片编辑面：背景和头像都在最终主页位置直接修改。
            Column({ space: SpaceTokens.sm }) {
            EditableProfilePreview({
              avatar: this.avatar,
              avatarPreview: $avatarPreview,
              nickname: this.nickname,
              bio: this.bio,
              selectedGender: this.selectedGender,
              profileId: this.profileId,
              followingCount: this.followingCount,
              followerCount: this.followerCount,
              totalLikes: this.totalLikes,
              profileBackground: this.profileBackground,
              profileBackgroundPreview: $profileBackgroundPreview,
              backgroundStatus: this.backgroundStatus,
              uploadingBackground: this.uploadingProfileBackground,
              badge: this.badge,
              avatarFrame: this.avatarFrame,
              onPickBackground: (): void => { this.onPickProfileBackground(); },
              onPickAvatar: (): void => { this.onPickAvatar(); },
              onAvatarTap: (): void => {
                console.info('[FrameSheet] onAvatarTap fired');
                this.openFrameSheet();
              },
            })
            .scale({ x: this.uploadingProfileBackground ? MotionTokens.enterScale : 1, y: this.uploadingProfileBackground ? MotionTokens.enterScale : 1 })
            .animation({ duration: MotionTokens.control, curve: MotionCurves.standard });
          }
          .width('100%');

          // 昵称
          Column({ space: SpaceTokens.sm }) {
            Text('昵称')
              .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.callout.weight).fontColor(ColorTokens.primary)
              .alignSelf(ItemAlign.Start);
            // 官方原生 TextInput：实色填充底（subtle）+ lg 胶囊圆角，与页面既有输入观感一致
            TextInput({ placeholder: '请输入昵称', text: this.nickname })
              .direction(Direction.Ltr)
              .fontSize(16).fontFamily(TypeTokens.fontFamily)
              .lineHeight(23.2)
              .fontColor(ColorTokens.primary)
              // 占位文字对比度 ≥4.5:1（AGC 色彩审核项）：系统默认灰不达标，统一走 tertiary
              .placeholderColor(ColorTokens.tertiary)
              .width('100%').height(40)
              .backgroundColor(ColorTokens.subtle)
              .borderRadius(RadiusTokens.lg)
              .padding({ left: SpaceTokens.md, right: SpaceTokens.md, top: 0, bottom: 0 })
              .onChange((v: string): void => { this.nickname = v; });
            Text(this.nickname.trim().length + '/20')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.tertiary)
              .alignSelf(ItemAlign.End);
          }
          .width('100%');

          // 个人简介
          Column({ space: SpaceTokens.sm }) {
            Text('个人简介')
              .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.callout.weight).fontColor(ColorTokens.primary)
              .alignSelf(ItemAlign.Start);
            // 官方原生 TextArea：多行输入，实色填充底（subtle）+ lg 圆角，上下留内边距避免首行贴边
            TextArea({ placeholder: '介绍一下自己吧（选填）', text: this.bio })
              .direction(Direction.Ltr)
              .fontSize(16).fontFamily(TypeTokens.fontFamily)
              .lineHeight(23.2)
              .fontColor(ColorTokens.primary)
              .placeholderColor(ColorTokens.tertiary)
              .width('100%').height(96)
              .backgroundColor(ColorTokens.subtle)
              .borderRadius(RadiusTokens.lg)
              .padding({ left: SpaceTokens.md, right: SpaceTokens.md, top: SpaceTokens.sm, bottom: SpaceTokens.sm })
              .onChange((v: string): void => { this.bio = v; });
            Text(this.bio.length + '/100')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.tertiary)
              .alignSelf(ItemAlign.End);
          }
          .width('100%');

          // 性别选择
          Column({ space: SpaceTokens.sm }) {
            Text('性别')
              .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.callout.weight).fontColor(ColorTokens.primary)
              .alignSelf(ItemAlign.Start);
            ImmersiveSegmentBar({
              items: EditProfilePage.GENDER_SEGMENTS,
              selectedIndex: $genderIndex,
              fillWidth: true,
              // Scroll 滚动子树 uiMaterial 不渲染——THICK 观感走 trackBlurFallback 通用模糊底。
              trackBlurFallback: true,
              onSelect: (index: number): void => { this.selectedGender = EditProfilePage.GENDER_KEYS[index]; },
            })
          }
          .width('100%');
        }
        .width('100%')
        .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: SpaceTokens.md, bottom: barBottomReserve() })
          }
          .width('100%')
          .constraintSize({ minHeight: '100%' })
      }
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .layoutWeight(1)
        .width('100%')
        .opacity(this.contentPresented ? 1 : 0)
        .translate({ y: this.contentPresented ? 0 : 16 })
        .animation({ duration: MotionTokens.container, curve: MotionCurves.emphasized })
        .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.editProfileTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition())
    }
    .width('100%')
    .height('100%')
  }
}
