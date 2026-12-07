import { Badge } from "@/components/ui/badge";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";

export type JobStatus = "Aktiv" | "På pause" | "Afsluttet" | "Over budget";

export type Job = {
  id: string;
  name: string;
  client: string;
  hours: number;
  budget: number;
  status: JobStatus;
};

const statusVariant: Record<JobStatus, "default" | "secondary" | "outline" | "destructive"> = {
  Aktiv: "default",
  "På pause": "secondary",
  Afsluttet: "outline",
  "Over budget": "destructive",
};

const numberFormat = new Intl.NumberFormat("da-DK");

export function JobsTable({ jobs }: { jobs: Job[] }) {
  return (
    <Table>
      <TableHeader>
        <TableRow>
          <TableHead>Job</TableHead>
          <TableHead>Kunde</TableHead>
          <TableHead className="text-right">Timer</TableHead>
          <TableHead className="text-right">Budget</TableHead>
          <TableHead>Status</TableHead>
        </TableRow>
      </TableHeader>
      <TableBody>
        {jobs.map((job) => (
          <TableRow key={job.id}>
            <TableCell className="text-base font-medium">{job.name}</TableCell>
            <TableCell className="text-base">{job.client}</TableCell>
            <TableCell className="text-right text-base tabular-nums">
              {numberFormat.format(job.hours)} t
            </TableCell>
            <TableCell className="text-right text-base tabular-nums">
              {numberFormat.format(job.budget)} kr.
            </TableCell>
            <TableCell>
              <Badge variant={statusVariant[job.status]}>{job.status}</Badge>
            </TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
}
