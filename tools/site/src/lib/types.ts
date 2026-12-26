export interface RuleRow {
	member: string;
	rule: string;
}

export interface SiteData {
	version: string;
	repoUrl: string;
	studioChecks: number;
	studioDate: string;
	nuntiareVersion: string;
	reachStuds: number;
	missStuds: number;
	rules: RuleRow[];
}

export interface QuickStartTab {
	id: string;
	label: string;
	title: string;
	code: string;
}

export interface QuickStartData {
	tabs: QuickStartTab[];
	lead: string;
}
