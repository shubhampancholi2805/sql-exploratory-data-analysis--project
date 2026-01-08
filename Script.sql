select * from gold.dim_customers;
select * from gold.dim_products;
select * from gold.fact_sales;

/*#Change over Time
Analyze how a measure evolves over a time .
Helps track trends and identify seasonality in your data .
*/

--1. Analyze sales performance over time.
--with year
select extract(year from order_date) as year,
		sum(sales_amount) as total_sales,
		count(distinct customer_key) as customer_count
from gold.fact_sales
where extract(year from order_date) is not null
group by 1
order by 1
;

--with month
select extract(year from order_date) as year,
		extract(month from order_date) as month,
		sum(sales_amount) as total_sales,
		count(distinct customer_key) as customer_count
from gold.fact_sales
where extract(year from order_date) is not null
group by 1,2
order by 1,2
;

--with date_trunc()
--*
select date_trunc('year', order_date) as order,
		sum(sales_amount) as total_sales,
		count(distinct customer_key) as customer_count
from gold.fact_sales
where extract(year from order_date) is not null
group by 1
order by 1
;

--*
select date_trunc('month', order_date) as order,
		sum(sales_amount) as total_sales,
		count(distinct customer_key) as customer_count
from gold.fact_sales
where extract(year from order_date) is not null
group by 1
order by 1
;

/*#Cumulative Analysis
Aggregate the data progressively over time .
Helps to understand whether our buisness is growing or declining .
*/

--Calculate the total sales per month .
--and the runing total of sales over time .
select year,month,total_sales,
		sum(total_sales) over(partition by year order by year,month) as running_total_sales,
		round(avg(avg_price) over(partition by year order by year,month),0) as moving_average_price
from
(
select extract(year from order_date) as year,
		extract(month from order_date) as month,
		sum(sales_amount) as total_sales,
		avg(price) as avg_price
from gold.fact_sales
where extract(year from order_date) is not null
group by 1,2
order by 1,2
)

/*Performance Analysis
Comparing the current value to a target value .
Helps measure success and compare performance.
*/

/* Analyze the yearly performance of products by comparing their sales to both the average sales performance
of the product and the previous year's sales */
select year , product_name,current_year_sales,previous_year_sales, current_year_sales-previous_year_Sales as sales_diff,
		average_sales,round(current_year_sales-average_sales,0) as avg_diff
from
(select year,product_name,total_sales as current_year_sales,
		lag(total_Sales) over(partition by product_name order by year) previous_year_sales,
		round(avg(total_sales) over(partition by product_name ),0) average_sales
from
(select extract(year from f.order_date) as year,
		p.product_name,
		sum(f.sales_amount) as total_sales
from gold.fact_sales f
left join
gold.dim_products p on f.product_key=p.product_key
where extract(year from f.order_date) is not null
group by 1,2
order by 2,1
))

--#Part to whole
--Analyze how an individual part is performing compared to the overall,
--allowing us to understand which category has the greatest impact on the buisness .

--which categories contribute the most to overall sales?
select * , concat(round((sales_amount/overall_sales * 100 ),1),'%') as sales_proportion
from
(
select * , sum(sales_amount) over() as overall_sales
from
(select p.category,sum(f.sales_amount) as sales_amount
from gold.fact_Sales f
left join 
gold.dim_products p on f.product_key=p.product_key
group by 1
))

/*
#Data Segmentation 
Group the data Based on Specific Range .
Helps understand the correlation between two measures .
*/

--Segment products into cost ranges and count how many products fall into each segment .
select cost_range ,count(product_name) from 
(select product_name,cost,
		case when cost<100 then 'Below 100'
		when cost between 100 and 500 then '100-500'
		when cost between 500 and 1000 then '500-1000'
		else 'Above 1000'
		end as cost_range 
from gold.dim_products
)
group by 1

/*
Group Customers into three segments based on their spending behaviour :
	- VIP : Customers with atleast 12 months of history and spending more than 5000.
	- Regular: Customers with atleast 12 months of history but spending 5000 or less .
	- New : Customers with a lifespan less than 12 months .
And find the total number of customers by each group 
*/
with cte as 
(
select customer_key,customer_name,spending,lifespan,
		case when spending>5000 and lifespan >=12 then 'VIP'
			 when spending<=5000 and lifespan>=12 then 'Regular'
		else 'New' end as segment 
from
(
select customer_key,customer_name,spending,
		extract(year from age(max_date,min_date))*12 + extract(month from age(max_date,min_date)) as lifespan
from
(
select f.customer_key , concat(c.first_name,' ',c.last_name) as customer_name,max(f.order_date)as max_date
		,min(f.order_date) as min_date,sum(f.sales_amount) as spending
from gold.fact_Sales f
left join gold.dim_customers c on c.customer_key=f.customer_key
where order_date is not null
group by 1,2
order by 3 desc
)
order by 4 desc
))
select segment,count(customer_key) 
from cte
group by 1



/*
Customer Report
Purpose :
	-This report consolidates key customer metrics and behaviors 

Highlights :
	1. Gathers essential fields such as names ,ages ,and transaction details .
	2. Segments customers into categories (VIP,Regular,New) and age groups .
	3. Aggregates customer-level metrics:
		-total orders 
		-total sales
		-total quantity purchased 
		-total products
		-lifespan (in months)
	4. Calculate valuable KPI's :
		- recency (months since last order)
		- average order value 
		- average monthly spend 
*/
create or replace view gold.report_customers as 
with base_query as 
(
select f.order_number,f.product_key,f.order_date,f.sales_amount,f.quantity,
		c.customer_key,c.customer_number,concat(c.first_name,' ',c.last_name) as customer_name,
		extract(year from age(current_date,c.birth_date)) as age
from gold.fact_sales f 
left join gold.dim_customers c on f.customer_key=c.customer_key
where order_date is not null
)

,customer_aggregation as
(
select  customer_key,customer_number,customer_name,age,
		count(distinct order_number) as order_count ,count(distinct product_key) as total_products, 
		sum(sales_amount) as sales_amount,sum(quantity) as quantity,max(order_date) as last_order_date,
		extract(year from age(max(order_date),min(order_date)))*12 + 
		extract(months from age(max(order_date),min(order_date))) as lifespan
from base_query
group by 1,2,3,4
)

select customer_key,customer_number,customer_name,age,
		case when age <20 then 'under 20'
			when age between 20 and 29 then '20-29'
			when age between 30 and 39 then '30-39'
			when age between 40 and 49 then '40-49'	
			else '50 and Above' end as Age_group,
		order_count,total_products,sales_amount,quantity,lifespan,
		case when sales_amount>5000 and lifespan >=12 then 'VIP'
			 when sales_amount<=5000 and lifespan>=12 then 'Regular'
			 else 'New' end as segment,
		last_order_date,
		age(current_date,last_order_date) as recency,                      --recency
		case when order_count=0 then 0
			else sales_amount/order_count end as avg_order_value ,          --Avg_order_value
		case when lifespan=0 then 0
			else round(sales_amount/lifespan,0) end as avg_monthly_spent
from customer_aggregation

select * from gold.report_customers;


/*
Product Report
Purpose: This report consolidates key metrics and behaviors.

Highlights:
	1.Gathers essential fields such as product name ,category,subcategory, and cost .
	2.Segments products by revenue to identity High-Performance , Mid-Range, or Low Performers. 
	3.Aggregate product-Level Metrics:
		-Total Orders
		-Total Sales
		-Total Quantity Sold
		-Total Customers (unique)
		-Lifespan(in months)
	4.Calculate Valuable KPI's
		-Recency(months since last sale)
		-Average Order Revenue 
		-Average Monthly Revenue 
*/

CREATE OR REPLACE VIEW gold.report_products AS

WITH base_query AS (
/*---------------------------------------------------------------------------
1) Base Query: Retrieves core columns from fact_sales and dim_products
---------------------------------------------------------------------------*/
    SELECT
        f.order_number,
        f.order_date,
        f.customer_key,
        f.sales_amount,
        f.quantity,
        p.product_key,
        p.product_name,
        p.category,
        p.subcategory,
        p.cost
    FROM gold.fact_sales f
    LEFT JOIN gold.dim_products p
        ON f.product_key = p.product_key
    WHERE f.order_date IS NOT NULL
),

product_aggregations AS (
/*---------------------------------------------------------------------------
2) Product Aggregations: Summarizes key metrics at the product level
---------------------------------------------------------------------------*/
    SELECT
        product_key,
        product_name,
        category,
        subcategory,
        cost,

        /* Product lifespan in months */
        (
            EXTRACT(YEAR FROM age(MAX(order_date), MIN(order_date))) * 12
          + EXTRACT(MONTH FROM age(MAX(order_date), MIN(order_date)))
        )::int AS lifespan,

        MAX(order_date) AS last_sale_date,

        COUNT(DISTINCT order_number) AS total_orders,
        COUNT(DISTINCT customer_key) AS total_customers,
        SUM(sales_amount) AS total_sales,
        SUM(quantity) AS total_quantity,

        ROUND(
            AVG(sales_amount::numeric / NULLIF(quantity, 0)),
            1
        ) AS avg_selling_price

    FROM base_query
    GROUP BY
        product_key,
        product_name,
        category,
        subcategory,
        cost
)

/*---------------------------------------------------------------------------
3) Final Query: Product Performance Output
---------------------------------------------------------------------------*/
SELECT 
    product_key,
    product_name,
    category,
    subcategory,
    cost,
    last_sale_date,

    /* Recency in months */
    (
        EXTRACT(YEAR FROM age(CURRENT_DATE, last_sale_date)) * 12
      + EXTRACT(MONTH FROM age(CURRENT_DATE, last_sale_date))
    )::int AS recency_in_months,

    CASE
        WHEN total_sales > 50000 THEN 'High-Performer'
        WHEN total_sales >= 10000 THEN 'Mid-Range'
        ELSE 'Low-Performer'
    END AS product_segment,

    lifespan,
    total_orders,
    total_sales,
    total_quantity,
    total_customers,
    avg_selling_price,

    /* Average Order Revenue (AOR) */
    CASE 
        WHEN total_orders = 0 THEN 0
        ELSE total_sales / total_orders
    END AS avg_order_revenue,

    /* Average Monthly Revenue */
    CASE
        WHEN lifespan = 0 THEN total_sales
        ELSE total_sales / lifespan
    END AS avg_monthly_revenue
FROM product_aggregations;

select * from gold.report_products 
