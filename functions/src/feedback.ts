/**
 * 탈퇴 사유를 지울 때 쓰는 규칙. Firebase 없이 테스트한다(feedback.test.ts).
 */

/** 탈퇴 사유를 두는 기간(일). 개인정보처리방침(`public/privacy/index.html`)의 보관 기간과 같아야 한다. */
const deletionFeedbackRetentionDays = 365;

/** [now]에 지울 탈퇴 사유의 기준 시각. 이때나 그 전에 남긴 것(`createdAt`)을 지운다. */
export function deletionFeedbackCutoff(now: Date): Date {
  return new Date(now.getTime() - deletionFeedbackRetentionDays * 24 * 60 * 60 * 1000);
}
