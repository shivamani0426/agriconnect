export const orderIssueLabels={
 not_received:'Order not received',
 wrong_items:'Wrong or missing items',
 quality:'Quality concern',
 other:'Other issue'
} as const;

export type OrderIssue={
 category:keyof typeof orderIssueLabels;
 status:'open'|'resolved'|'dismissed';
 resolution:string|null;
};
