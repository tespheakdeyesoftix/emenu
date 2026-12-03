export type OfflineServerPreview = {
  businessId: string;
  businessName: string;
  branchId: string;
  branchName: string;
  authority: {
    deviceId: string;
    publicKey: string | null;
    epoch: string;
    lastSequence: number;
    timezone: string;
    enrolledAt: string;
    enrolledBy: string;
  } | null;
  credentials: {
    id: string;
    profileId: string;
    profileName: string;
    userId: string;
    deviceName: string;
    publicKey: string;
    createdAt: number;
    lastUsedAt: number;
  }[];
  activity: { workingDays: number; cashierShifts: number; unpaidBills: number };
  token: string | null;
  expiresAt: number;
};
export type OfflineServerResetResult = {
  auditId: string;
  revokedCredentials: number;
};
