const STORAGE_KEY = 'relay-onboarding-seen'

export function hasSeenOnboarding(): boolean {
  return localStorage.getItem(STORAGE_KEY) === 'true'
}

export function markOnboardingSeen(): void {
  localStorage.setItem(STORAGE_KEY, 'true')
}
